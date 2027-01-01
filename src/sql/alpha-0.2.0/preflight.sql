SELECT
    d.database_id AS binding_id,
    d.name AS binding_name,
    d.source_database_id AS snapshot_source_id,
    d.is_distributor AS is_distributor,
    d.state AS database_state,
    CONVERT(nvarchar(128), SERVERPROPERTY('ProductMajorVersion')) AS engine_major_text,
    CONVERT(int, SERVERPROPERTY('EngineEdition')) AS engine_edition,
    CONVERT(bigint, SERVERPROPERTY('EditionID')) AS edition_id,
    CONVERT(nvarchar(128), SERVERPROPERTY('ProductVersion')) AS build_text
FROM sys.databases AS d
WHERE d.database_id = DB_ID();
