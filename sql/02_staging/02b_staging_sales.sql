/*
P2 / 02b: rebuild staging.sales after 02a_staging_dims.sql succeeds.
One staging row is kept for every raw.sales row. Issues are flags, not filters.
Date bounds follow the measured snapshot: 2018-01-01 through 2018-05-09.
Revenue fields remain raw and are not interpreted in P2 v1.
*/
USE [fmcg];
SET NOCOUNT ON;
SET XACT_ABORT ON;

IF SCHEMA_ID(N'staging') IS NULL
    THROW 52010, 'Schema staging does not exist. Run sql/00_schemas.sql first.', 1;

IF OBJECT_ID(N'raw.sales', N'U') IS NULL
   OR OBJECT_ID(N'staging.products', N'U') IS NULL
   OR OBJECT_ID(N'staging.customers', N'U') IS NULL
   OR OBJECT_ID(N'staging.employees', N'U') IS NULL
    THROW 52011, 'raw.sales or a required staging dimension is missing. Run 02a first.', 1;

DECLARE @snapshot_start datetime2(7) = CONVERT(datetime2(7), '20180101', 112);
DECLARE @snapshot_end_exclusive datetime2(7) = CONVERT(datetime2(7), '20180510', 112);

BEGIN TRY
    BEGIN TRANSACTION;

    DROP TABLE IF EXISTS staging.sales;

    SELECT
        s.sales_id,
        NULLIF(LTRIM(RTRIM(s.transaction_number)), N'') AS transaction_number,
        TRY_CONVERT(datetime2(7), s.sales_date) AS sales_date,
        TRY_CONVERT(date, s.sales_date) AS sales_day,
        s.product_id,
        s.customer_id,
        s.salesperson_id AS employee_id,
        s.quantity,
        s.discount AS discount_raw,
        s.total_price AS total_price_raw,
        CONVERT(bit, CASE WHEN s.quantity IS NULL OR s.quantity <= 0 THEN 0 ELSE 1 END) AS is_quantity_valid,
        CONVERT(varchar(8), CASE
            WHEN s.product_id IS NULL THEN 'missing'
            WHEN p.product_id IS NULL THEN 'orphan'
            ELSE 'ok'
        END) AS product_key_status,
        CONVERT(varchar(8), CASE
            WHEN s.customer_id IS NULL THEN 'missing'
            WHEN c.customer_id IS NULL THEN 'orphan'
            ELSE 'ok'
        END) AS customer_key_status,
        CONVERT(varchar(8), CASE
            WHEN s.salesperson_id IS NULL THEN 'missing'
            WHEN e.employee_id IS NULL THEN 'orphan'
            ELSE 'ok'
        END) AS employee_key_status,
        CONVERT(bit, CASE WHEN s.discount BETWEEN 0 AND 1 THEN 1 ELSE 0 END) AS is_discount_in_0_1,
        CONVERT(bit, CASE
            WHEN s.sales_date >= @snapshot_start
             AND s.sales_date < @snapshot_end_exclusive THEN 1
            ELSE 0
        END) AS is_date_in_range
    INTO staging.sales
    FROM raw.sales AS s
    LEFT JOIN staging.products AS p
        ON p.product_id = s.product_id
    LEFT JOIN staging.customers AS c
        ON c.customer_id = s.customer_id
    LEFT JOIN staging.employees AS e
        ON e.employee_id = s.salesperson_id;

    ALTER TABLE staging.sales
        ADD CONSTRAINT PK_staging_sales PRIMARY KEY CLUSTERED (sales_id);

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

SELECT N'staging.sales rebuilt' AS result,
       N'One row per raw.sales row; no issue flags were used to filter rows.' AS details;
