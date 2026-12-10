# Permissions

The final permission matrix is pending query review. Do not grant sysadmin or broad database ownership solely to run the collector.

Each module must document required server and database permissions, version-specific differences, visibility limitations and behavior when access is denied. Validate grants against a dedicated least-privilege test account. The collector must not grant permissions itself.
