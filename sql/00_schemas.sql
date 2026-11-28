/*
Run in SSMS while connected to localhost with Windows Authentication.

The source collation below was captured by:
    python scripts/profile_source.py --phase A --snapshot-id <snapshot_id>

If you profile a different source environment, verify and update this value before running.

The script creates local database objects only. It creates no login or SQL user.
*/
USE master;
GO

DECLARE @database_name sysname = N'fmcg';
DECLARE @source_collation sysname = N'SQL_Latin1_General_CP1_CI_AS';

IF @source_collation LIKE N'%[^A-Za-z0-9_]%'
    THROW 50001, 'The source collation contains unsupported characters.', 1;

IF DB_ID(@database_name) IS NULL
BEGIN
    DECLARE @create_database_sql nvarchar(max) =
        N'CREATE DATABASE ' + QUOTENAME(@database_name) + N' COLLATE ' + @source_collation + N';';
    EXEC sys.sp_executesql @create_database_sql;
END;

IF CONVERT(sysname, DATABASEPROPERTYEX(@database_name, N'Collation')) <> @source_collation
    THROW 50002, 'Database fmcg exists with a collation different from the source. Recreate it or select a database with the source collation.', 1;
GO

ALTER DATABASE [fmcg] SET RECOVERY SIMPLE;
GO

USE [fmcg];
GO

IF SCHEMA_ID(N'raw') IS NULL EXEC(N'CREATE SCHEMA raw;');
IF SCHEMA_ID(N'staging') IS NULL EXEC(N'CREATE SCHEMA staging;');
IF SCHEMA_ID(N'mart') IS NULL EXEC(N'CREATE SCHEMA mart;');
IF SCHEMA_ID(N'audit') IS NULL EXEC(N'CREATE SCHEMA audit;');
GO

IF OBJECT_ID(N'audit.profile_run', N'U') IS NULL
BEGIN
    CREATE TABLE audit.profile_run (
        profile_run_id uniqueidentifier NOT NULL PRIMARY KEY,
        snapshot_id nvarchar(80) NOT NULL UNIQUE,
        started_at_utc datetime2(7) NOT NULL,
        completed_at_utc datetime2(7) NULL,
        status nvarchar(32) NOT NULL,
        source_database nvarchar(128) NOT NULL,
        source_schema nvarchar(128) NOT NULL,
        source_database_collation nvarchar(128) NULL,
        source_schema_hash char(64) NOT NULL,
        output_metadata_path nvarchar(500) NOT NULL,
        failure_summary nvarchar(1000) NULL,
        CONSTRAINT CK_profile_run_status
            CHECK (status IN (N'started', N'succeeded', N'failed'))
    );
END;
GO

IF OBJECT_ID(N'audit.source_schema_catalog', N'U') IS NULL
BEGIN
    CREATE TABLE audit.source_schema_catalog (
        profile_run_id uniqueidentifier NOT NULL,
        table_schema nvarchar(128) NOT NULL,
        table_name nvarchar(128) NOT NULL,
        column_name nvarchar(128) NOT NULL,
        ordinal_position int NOT NULL,
        data_type nvarchar(128) NOT NULL,
        is_nullable nvarchar(3) NOT NULL,
        character_maximum_length int NULL,
        numeric_precision int NULL,
        numeric_scale int NULL,
        datetime_precision int NULL,
        CONSTRAINT PK_source_schema_catalog
            PRIMARY KEY (profile_run_id, table_schema, table_name, ordinal_position),
        CONSTRAINT FK_source_schema_catalog_profile_run
            FOREIGN KEY (profile_run_id) REFERENCES audit.profile_run(profile_run_id)
    );
END;
GO

IF OBJECT_ID(N'audit.source_constraint_catalog', N'U') IS NULL
BEGIN
    CREATE TABLE audit.source_constraint_catalog (
        profile_run_id uniqueidentifier NOT NULL,
        constraint_type nvarchar(60) NOT NULL,
        constraint_name nvarchar(128) NOT NULL,
        table_schema nvarchar(128) NOT NULL,
        table_name nvarchar(128) NOT NULL,
        column_name nvarchar(128) NOT NULL,
        ordinal_position int NOT NULL,
        CONSTRAINT PK_source_constraint_catalog
            PRIMARY KEY (profile_run_id, constraint_name, ordinal_position),
        CONSTRAINT FK_source_constraint_catalog_profile_run
            FOREIGN KEY (profile_run_id) REFERENCES audit.profile_run(profile_run_id)
    );
END;
GO

IF OBJECT_ID(N'audit.load_audit', N'U') IS NULL
BEGIN
    CREATE TABLE audit.load_audit (
        load_audit_id bigint IDENTITY(1,1) NOT NULL PRIMARY KEY,
        run_id uniqueidentifier NOT NULL,
        table_name nvarchar(128) NOT NULL,
        metric_name nvarchar(256) NOT NULL,
        source_value_json nvarchar(max) NULL,
        raw_value_json nvarchar(max) NULL,
        result nvarchar(32) NOT NULL,
        checked_at_utc datetime2(7) NOT NULL,
        notes nvarchar(1000) NULL,
        CONSTRAINT UQ_load_audit_run_table_metric UNIQUE (run_id, table_name, metric_name)
    );
END;
GO
