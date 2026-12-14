#Requires -Version 7.6
# AppEng SQL Server Data Collector. Adapted for the public 0.3.0 contract.
Set-StrictMode -Version Latest
$script:Repository = [IO.Path]::GetFullPath([IO.Path]::Combine($PSScriptRoot, '../../..'))
$script:MaxBytes = 1MB
$script:Utf8 = [Text.UTF8Encoding]::new($false, $true)
# SHA-256 over UTF-8 schema text with LF endings. See schemas/README.md.
$script:SchemaDigest = '9aee2ec8be8a0f181b6fff7f4cf76bebff3e29594d920de2f1db693c7d70dba2'

function Get-PackagedSchema {
    $file = [IO.Path]::Combine($script:Repository, 'schemas/configuration/collector.config.0.3.0.schema.json')
    [IO.File]::ReadAllText($file, $script:Utf8)
}

function Read-ConfigurationText([string]$Path) {
    # Use literal native paths, never PowerShell providers or wildcard expansion.
    try {
        if ($Path -match '^[\\/]{2}') { throw 'Network input' }
        $file = [IO.Path]::GetFullPath($Path, $PWD.ProviderPath)
        if ($file -match '^[\\/]{2}') { throw 'Network input' }
        $volume = Get-VolumeState $file
        if ($volume -in 'Remote','Root') { throw 'Unsafe input' }
        if ($volume -eq 'Local' -and (Get-ComponentState $file) -ne 'File') { throw 'Invalid input' }
        if (-not [IO.File]::Exists($file)) { throw 'Missing input' }
        $stream = [IO.File]::OpenRead($file)
        try {
            $size = $stream.Length
            if ($size -gt $script:MaxBytes) { throw 'Size' }
            $buffer = [byte[]]::new([int]$size)
            $stream.ReadExactly($buffer, 0, $buffer.Length)
            if ($stream.ReadByte() -ne -1) { throw 'Changed' }
            $text = $script:Utf8.GetString($buffer)
            if ($text.StartsWith([char]0xfeff)) { $text = $text.Substring(1) }
            return $text
        } finally { $stream.Dispose() }
    } catch {
        if ($_.Exception.Message -eq 'Size') { throw 'Configuration size exceeds the limit.' }
        throw 'Configuration input could not be read as UTF-8.'
    }
}

function Assert-JsonElement([System.Text.Json.JsonElement]$Element) {
    switch ($Element.ValueKind) {
        'Object' {
            $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            foreach ($member in $Element.EnumerateObject()) {
                if (-not $seen.Add($member.Name)) { throw 'Duplicate key' }
                # Bound traversal of objects full of tiny values. The schema
                # enforces the exact keys (at most seven in this version).
                if ($seen.Count -gt 16) { throw 'Unexpected property count' }
                Assert-JsonElement $member.Value
            }
        }
        'Array' {
            # The only array in the contract is the explicit database list.
            if ($Element.GetArrayLength() -gt 256) { throw 'Invalid list length' }
            foreach ($item in $Element.EnumerateArray()) {
                if ($item.ValueKind -ne 'String') { throw 'Invalid identifier type' }
                $null = $item.GetString()
            }
        }
        'Number' {
            # No rounding, string conversions or exponential forms for integer controls.
            $number = 0
            if (-not $Element.TryGetInt32([ref]$number)) { throw 'Invalid integer' }
        }
        'String' { $null = $Element.GetString() }
    }
}

function Assert-Endpoint([string]$Server) {
    # Parse only. No DNS, SQL client, credential or connection-string processing.
    $pattern = '\A(?:tcp:)?(?<address>\[[0-9A-Fa-f:.]+\]|[A-Za-z0-9.-]+)(?:\\[A-Za-z_][A-Za-z0-9_]{0,15}|,(?<port>[1-9][0-9]{0,4}))?\z'
    if ($Server -cnotmatch $pattern -or [int]$Matches['port'] -gt 65535) {
        throw 'Invalid SQL endpoint.'
    }
    $address = $Matches.address
    $ip = $null
    if ($address.StartsWith('[')) {
        if (-not [Net.IPAddress]::TryParse($address, [ref]$ip) -or
            $ip.AddressFamily -ne [Net.Sockets.AddressFamily]::InterNetworkV6) {
            throw 'Invalid SQL endpoint.'
        }
    } elseif ([Net.IPAddress]::TryParse($address, [ref]$ip)) {
        if ($ip.ToString() -cne $address) { throw 'Invalid SQL endpoint.' }
    } else {
        if ($address.Length -gt 253 -or $address -match '^[0-9.]+$') { throw 'Invalid SQL endpoint.' }
        foreach ($label in $address.Split('.')) {
            if ($label -cnotmatch '\A[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\z') {
                throw 'Invalid SQL endpoint.'
            }
        }
    }
}

function ConvertFrom-ConfigurationText([string]$Json) {
    try { $length = $script:Utf8.GetByteCount($Json) } catch { throw 'Invalid JSON encoding.' }
    if ($length -gt $script:MaxBytes) { throw 'Configuration size exceeds the limit.' }
    try {
        $options = [System.Text.Json.JsonDocumentOptions]@{ MaxDepth = 8 }
        $doc = [System.Text.Json.JsonDocument]::Parse($Json, $options)
        try {
            if ($doc.RootElement.ValueKind -ne 'Object') { throw 'Invalid root' }
            Assert-JsonElement $doc.RootElement
        } finally { $doc.Dispose() }
    } catch { throw 'Invalid or ambiguous configuration JSON.' }

    try {
        $schema = Get-PackagedSchema
        $bytes = $script:Utf8.GetBytes($schema.ReplaceLineEndings("`n"))
        $digest = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))
        if ($digest -ne $script:SchemaDigest) { throw 'Unexpected schema' }
        $valid = Microsoft.PowerShell.Utility\Test-Json -Json $Json -Schema $schema -ErrorAction Stop
        if ($valid -isnot [bool] -or -not $valid) { throw 'Rejected' }
    } catch { throw 'Configuration schema validation failed.' }

    try {
        $data = Microsoft.PowerShell.Utility\ConvertFrom-Json -InputObject $Json -AsHashtable -DateKind String -Depth 8 -ErrorAction Stop
    } catch { throw 'Invalid configuration JSON.' }
    Assert-Endpoint $data.connection.server
    $names = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($name in $data.scope.authorized_databases) {
        if ([string]::IsNullOrWhiteSpace($name) -or $name.Contains([char]0) -or -not $names.Add($name)) {
            throw 'Invalid database identifier.'
        }
    }
    return $data
}

function Get-ScopeGrant($Data) {
    $scope = $Data.scope
    if ($scope.allow_instance_wide_collection -isnot [bool] -or
        $scope.all_visible_user_databases -isnot [bool] -or
        $scope.authorized_databases -isnot [array] -or
        ($scope.all_visible_user_databases -and $scope.authorized_databases.Count -gt 0)) {
        throw 'Invalid configuration scope.'
    }
    $database = $scope.all_visible_user_databases -or $scope.authorized_databases.Count -gt 0
    [pscustomobject]@{
        InstanceAuthorized = $scope.allow_instance_wide_collection
        DatabaseAuthorized = $database
        AllVisibleUserDatabases = $scope.all_visible_user_databases
        AuthorizedDatabases = $scope.authorized_databases.Clone()
        ScopeGranted = $scope.allow_instance_wide_collection -or $database
    }
}

function Assert-ConfigurationValue($Value, [int]$Depth = 0) {
    # ConvertTo-Json can turn dates, GUIDs and other CLR objects into strings.
    # Check types first so serialization cannot invent a database identifier.
    if ($Depth -gt 8) { throw 'Invalid configuration depth.' }
    if ($Value -is [Collections.IDictionary]) {
        foreach ($entry in $Value.GetEnumerator()) {
            if ($entry.Key -isnot [string]) { throw 'Invalid configuration key.' }
            Assert-ConfigurationValue $entry.Value ($Depth + 1)
        }
    } elseif ($Value -is [array]) {
        if ($Value.Rank -ne 1 -or $Value.Length -gt 256) { throw 'Invalid configuration list.' }
        foreach ($item in $Value) {
            if ($item -isnot [string]) { throw 'Invalid configuration identifier.' }
        }
    } elseif ($Value -isnot [string] -and $Value -isnot [bool] -and
              $Value -isnot [int] -and $Value -isnot [long]) {
        throw 'Invalid configuration value.'
    }
}

function Test-CollectionAuthorization {
    [CmdletBinding()]
    param([Parameter(Mandatory)][Collections.IDictionary]$Configuration)
    # This API accepts in-memory data. Never coerce an unvalidated flag to Boolean.
    try {
        Assert-ConfigurationValue $Configuration
        $json = Microsoft.PowerShell.Utility\ConvertTo-Json -InputObject $Configuration -Depth 8 -Compress -WarningAction Stop -ErrorAction Stop
    } catch { throw 'Invalid configuration object.' }
    Get-ScopeGrant (ConvertFrom-ConfigurationText $json)
}

function Get-LinuxMountState([string]$Path, [string[]]$Lines) {
    # Check every containing mount before touching the destination. A mount's
    # filesystem type alone cannot establish trustworthy physical storage.
    $rootFound = $false
    $unknown = $false
    $mounts = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($line in $Lines) {
        $parts = $line -split ' - ', 2
        if ($parts.Count -ne 2) { return 'Unknown' }
        $fields = $parts[0].Split(' ')
        if ($fields.Count -lt 6) { return 'Unknown' }
        $point = $fields[4].Replace('\040',' ').Replace('\011',"`t").Replace('\012',"`n").Replace('\134','\')
        if (-not $point.StartsWith('/')) { return 'Unknown' }
        if ($point -ceq '/') { $rootFound = $true }
        elseif (-not $point.Equals($Path) -and -not $Path.StartsWith($point+'/', [StringComparison]::Ordinal)) { continue }
        $type = $parts[1].Split(' ')[0]
        if ($type -in 'nfs','nfs4','cifs','smb3','9p','ceph','fuse.sshfs','autofs') { return 'Remote' }
        if ($point.Equals($Path)) { return 'Root' }
        if ($fields[3] -ne '/' -or $type -notin 'ext4','xfs','btrfs','tmpfs' -or -not $mounts.Add($point)) {
            $unknown = $true
        }
    }
    if (-not $rootFound -or $unknown) { return 'Unknown' }
    return 'Local'
}

function Get-VolumeState([string]$Path) {
    try {
        if ($IsLinux) {
            return Get-LinuxMountState $Path ([IO.File]::ReadAllLines('/proc/self/mountinfo'))
        } elseif ($IsWindows) {
            $root = [IO.Path]::GetPathRoot($Path)
            $type = [IO.DriveInfo]::new($root).DriveType
            if ($type -eq 'Network') { return 'Remote' }
            if ($type -eq 'Fixed') { return 'Local' }
        }
    } catch { return 'Unknown' }
    return 'Unknown'
}

function Get-ComponentState([string]$Path) {
    try {
        $root = [IO.Path]::GetPathRoot($Path)
        $current = $root
        foreach ($part in $Path.Substring($root.Length).Split([IO.Path]::DirectorySeparatorChar)) {
            $current = [IO.Path]::Combine($current, $part)
            $info = [IO.FileInfo]::new($current)
            # Inspect the link itself before requesting attributes on Unix.
            if (-not $IsWindows -and $null -ne $info.LinkTarget) { return 'Link' }
            $attributes = $info.Attributes
            if ([int]$attributes -eq -1) { return 'Missing' }
            if ($attributes -band [IO.FileAttributes]::ReparsePoint) { return 'Link' }
            if (-not ($attributes -band [IO.FileAttributes]::Directory)) {
                if ($current.Equals($Path)) { return 'File' }
                return 'Invalid'
            }
        }
        return 'Local'
    } catch { return 'Unknown' }
}

function Get-OutputStorageState([string]$Path) {
    $volume = Get-VolumeState $Path
    if ($volume -ne 'Local') { return $volume }
    Get-ComponentState $Path
}

function Assert-WindowsDirectorySyntax([string]$Path) {
    # Check every segment before normalization, including DOS devices with
    # extensions, superscript port numbers and alternate data stream syntax.
    $device = '\A(?:con|prn|aux|nul|conin\$|conout\$|(?:com|lpt)[1-9\u00b9\u00b2\u00b3]) *(?:\.|\z)'
    $options = [Text.RegularExpressions.RegexOptions]'IgnoreCase,CultureInvariant'
    if ($Path -cnotmatch '\A[A-Za-z]:[\\/]') { throw 'Invalid Windows output directory.' }
    foreach ($segment in $Path.Substring(3) -split '[\\/]') {
        if ($segment.Length -eq 0 -or $segment.Equals('.')) { continue }
        if ($segment -match '[:*?"<>|]|[. ]\z' -or [regex]::IsMatch($segment, $device, $options)) {
            throw 'Invalid Windows output directory.'
        }
    }
}

function Resolve-CollectorOutputPath {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    if ($Path -match '^[\\/]{2}') { throw 'Network and device output paths are forbidden.' }
    if (-not [IO.Path]::IsPathFullyQualified($Path) -or $Path -match '[\x00-\x1f\x7f]' -or
        $Path -match '(^|[\\/])\.\.([\\/]|$)' -or $Path -cne $Path.Trim()) {
        throw 'Expected an unambiguous absolute output directory.'
    }
    if ($IsWindows) {
        Assert-WindowsDirectorySyntax $Path
    } elseif ($Path.Contains('\')) { throw 'Invalid native output directory.' }
    try { $full = [IO.Path]::TrimEndingDirectorySeparator([IO.Path]::GetFullPath($Path)) }
    catch { throw 'Invalid output directory.' }
    if ($full -eq [IO.Path]::GetPathRoot($full)) { throw 'Output cannot be a filesystem root.' }
    $comparison = if ($IsLinux) { [StringComparison]::Ordinal } else { [StringComparison]::OrdinalIgnoreCase }
    if ($full.Equals($script:Repository, $comparison) -or
        $full.StartsWith($script:Repository + [IO.Path]::DirectorySeparatorChar, $comparison)) {
        throw 'Output must be outside the repository.'
    }
    $state = Get-OutputStorageState $full
    if ($state -notin 'Local','Missing','Unknown') {
        throw 'Output storage is not a permitted local directory.'
    }
    return $full
}

function Assert-OutputStorage([string]$Path) {
    if ((Get-OutputStorageState $Path) -ne 'Local') {
        throw 'Execution requires verified local output storage.'
    }
    # Inspection is only a snapshot. No race-safe preparation/export boundary exists yet.
    throw 'Execution blocked until output storage can be securely opened and revalidated.'
}

function ConvertTo-ConfigurationView([string]$Json, [switch]$ForExecution) {
    $data = ConvertFrom-ConfigurationText $Json
    $grant = Get-ScopeGrant $data
    if ($ForExecution) {
        if (-not $grant.ScopeGranted) { throw 'Execution requires explicit collection scope.' }
        if ($data.connection.trust_server_certificate) {
            throw 'Execution requires approval and audit for a certificate override.'
        }
    }
    $data.output.directory = Resolve-CollectorOutputPath $data.output.directory
    [pscustomobject]@{ Configuration = $data; Authorization = $grant }
}

function Test-CollectorConfiguration {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Json)
    $null = ConvertTo-ConfigurationView $Json
    return $true
}

function Import-CollectorConfiguration {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    ConvertTo-ConfigurationView (Read-ConfigurationText $Path)
}

function Assert-CollectorExecutionAuthorized {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)
    $view = ConvertTo-ConfigurationView (Read-ConfigurationText $Path) -ForExecution
    Assert-OutputStorage $view.Configuration.output.directory
}

Export-ModuleMember -Function Import-CollectorConfiguration, Test-CollectorConfiguration,
    Test-CollectionAuthorization, Resolve-CollectorOutputPath, Assert-CollectorExecutionAuthorized
