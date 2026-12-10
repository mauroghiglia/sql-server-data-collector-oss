# Data collection policy

Collect only approved SQL Server metadata necessary for health and security assessment. Potential categories include configuration, database inventory, operational counters and security metadata.

Exclude application rows, passwords, authentication secrets and query text by default. Metadata may still identify infrastructure or individuals. Any optional sensitive field requires explicit documentation and operator consent.

Keep packages local. Operators decide whether, how and with whom to share them. Retention and deletion remain under operator control. Use synthetic data for public examples.
