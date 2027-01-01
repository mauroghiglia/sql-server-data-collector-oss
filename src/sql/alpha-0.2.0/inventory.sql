SELECT
    d.database_id AS binding_id,
    d.name AS binding_name,
    d.source_database_id AS snapshot_source_id,
    d.is_distributor AS is_distributor,
    d.state AS database_state,
    d.compatibility_level AS compatibility_level,
    d.is_read_only AS is_read_only
FROM sys.databases AS d
WHERE d.database_id = DB_ID();
