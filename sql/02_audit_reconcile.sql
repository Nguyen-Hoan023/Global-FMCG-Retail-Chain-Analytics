/*
   E5 migration: audit.load_audit stores one reconciliation metric per row.
   It can replace only the earlier wide JSON design when that table is empty.
*/
USE [fmcg];
GO

SET XACT_ABORT ON;
GO

IF OBJECT_ID(N'audit.load_audit', N'U') IS NOT NULL
   AND COL_LENGTH(N'audit.load_audit', N'metric_name') IS NULL
BEGIN
    IF EXISTS (SELECT 1 FROM audit.load_audit)
        THROW 51000, 'Cannot migrate audit.load_audit because it contains existing audit rows.', 1;

    DROP TABLE audit.load_audit;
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
