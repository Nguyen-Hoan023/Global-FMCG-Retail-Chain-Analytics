/* P3 / 03a: rebuild mart dimensions from validated staging.
   Run after P2. Rebuilding dimensions invalidates fact surrogate keys;
   always rerun 03b and then 03c. */
USE [fmcg];
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET ARITHABORT ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET NUMERIC_ROUNDABORT OFF;
SET NOCOUNT ON;
SET XACT_ABORT ON;

IF SCHEMA_ID(N'mart') IS NULL
    THROW 53000, 'Schema mart does not exist. Run sql/00_schemas.sql first.', 1;
IF OBJECT_ID(N'staging.sales', N'U') IS NULL OR OBJECT_ID(N'staging.products', N'U') IS NULL
   OR OBJECT_ID(N'staging.categories', N'U') IS NULL OR OBJECT_ID(N'staging.customers', N'U') IS NULL
   OR OBJECT_ID(N'staging.cities', N'U') IS NULL OR OBJECT_ID(N'staging.countries', N'U') IS NULL
   OR OBJECT_ID(N'staging.employees', N'U') IS NULL
    THROW 53001, 'Required staging tables are missing. Run P2 first.', 1;

DECLARE @min_date date, @max_date date;
SELECT @min_date = MIN(sales_day), @max_date = MAX(sales_day)
FROM staging.sales WHERE sales_day IS NOT NULL;
IF @min_date IS NULL THROW 53002, 'staging.sales contains no valid sales_day.', 1;
IF DATEDIFF(DAY, @min_date, @max_date) > 400
    THROW 53003, 'Date span exceeds 400 days; review the source snapshot.', 1;

BEGIN TRY
    BEGIN TRANSACTION;
    -- Fact is removed first because its dimension keys will be regenerated.
    DROP TABLE IF EXISTS mart.fact_sales;
    DROP TABLE IF EXISTS mart.dim_date;
    DROP TABLE IF EXISTS mart.dim_product;
    DROP TABLE IF EXISTS mart.dim_customer;
    DROP TABLE IF EXISTS mart.dim_employee;

    CREATE TABLE mart.dim_date (
        date_key int NOT NULL CONSTRAINT PK_mart_dim_date PRIMARY KEY,
        full_date date NULL, [year] smallint NULL, [quarter] tinyint NULL,
        month_num tinyint NULL, month_name nvarchar(20) NOT NULL,
        year_month char(7) NOT NULL, iso_week tinyint NULL,
        day_of_week_num tinyint NULL, day_name nvarchar(20) NOT NULL,
        is_weekend bit NULL, is_partial_month bit NULL
    );
    ;WITH calendar_days AS (
        SELECT @min_date AS d
        UNION ALL SELECT DATEADD(DAY, 1, d) FROM calendar_days WHERE d < @max_date
    )
    INSERT INTO mart.dim_date
        (date_key, full_date, [year], [quarter], month_num, month_name, year_month,
         iso_week, day_of_week_num, day_name, is_weekend, is_partial_month)
    SELECT YEAR(d) * 10000 + MONTH(d) * 100 + DAY(d), d, YEAR(d), DATEPART(QUARTER, d), MONTH(d),
        N'Tháng ' + CONVERT(nvarchar(2), MONTH(d)), LEFT(CONVERT(char(10), d, 23), 7), DATEPART(ISO_WEEK, d),
        (DATEDIFF(DAY, CONVERT(date, '19000101', 112), d) % 7) + 1,
        CHOOSE((DATEDIFF(DAY, CONVERT(date, '19000101', 112), d) % 7) + 1,
            N'Thứ Hai', N'Thứ Ba', N'Thứ Tư', N'Thứ Năm', N'Thứ Sáu', N'Thứ Bảy', N'Chủ Nhật'),
        CASE WHEN (DATEDIFF(DAY, CONVERT(date, '19000101', 112), d) % 7) + 1 >= 6 THEN 1 ELSE 0 END,
        CASE WHEN DATEFROMPARTS(YEAR(d), MONTH(d), 1) < @min_date OR EOMONTH(d) > @max_date THEN 1 ELSE 0 END
    FROM calendar_days OPTION (MAXRECURSION 0);
    INSERT INTO mart.dim_date
        (date_key, full_date, [year], [quarter], month_num, month_name, year_month,
         iso_week, day_of_week_num, day_name, is_weekend, is_partial_month)
    VALUES (-1, NULL, NULL, NULL, NULL, N'Không rõ ngày', 'Unknown', NULL, NULL, N'Không rõ ngày', NULL, NULL);

    CREATE TABLE mart.dim_product (
        product_key int NOT NULL CONSTRAINT PK_mart_dim_product PRIMARY KEY,
        product_id int NULL, product_name nvarchar(255) NOT NULL,
        category_name nvarchar(255) NOT NULL, product_class nvarchar(15) NOT NULL,
        resistant nvarchar(15) NOT NULL, is_allergic nvarchar(20) NOT NULL,
        vitality_days int NULL, price_raw decimal(12,4) NULL
    );
    INSERT INTO mart.dim_product
        (product_key, product_id, product_name, category_name, product_class, resistant, is_allergic, vitality_days, price_raw)
    VALUES (-1, NULL, N'Unknown', N'Unknown', N'Unknown', N'Unknown', N'Unknown', NULL, NULL);
    INSERT INTO mart.dim_product
        (product_key, product_id, product_name, category_name, product_class, resistant, is_allergic, vitality_days, price_raw)
    SELECT CONVERT(int, ROW_NUMBER() OVER (ORDER BY p.product_id)), p.product_id,
        COALESCE(p.product_name, N'Unknown'), COALESCE(c.category_name, N'Unknown'),
        COALESCE(p.product_class, N'Unknown'), COALESCE(p.resistant, N'Unknown'),
        COALESCE(p.is_allergic, N'Unknown'), p.vitality_days, p.price_raw
    FROM staging.products p LEFT JOIN staging.categories c ON c.category_id = p.category_id;
    CREATE UNIQUE INDEX UX_mart_dim_product_id ON mart.dim_product(product_id) WHERE product_id IS NOT NULL;

    CREATE TABLE mart.dim_customer (
        customer_key int NOT NULL CONSTRAINT PK_mart_dim_customer PRIMARY KEY,
        customer_id int NULL, city_name nvarchar(255) NOT NULL, country_name nvarchar(255) NOT NULL
    );
    INSERT INTO mart.dim_customer (customer_key, customer_id, city_name, country_name)
    VALUES (-1, NULL, N'Unknown', N'Unknown');
    INSERT INTO mart.dim_customer (customer_key, customer_id, city_name, country_name)
    SELECT CONVERT(int, ROW_NUMBER() OVER (ORDER BY cu.customer_id)), cu.customer_id,
        COALESCE(ci.city_name, N'Unknown'), COALESCE(co.country_name, N'Unknown')
    FROM staging.customers cu
    LEFT JOIN staging.cities ci ON ci.city_id = cu.city_id
    LEFT JOIN staging.countries co ON co.country_id = ci.country_id;
    CREATE UNIQUE INDEX UX_mart_dim_customer_id ON mart.dim_customer(customer_id) WHERE customer_id IS NOT NULL;

    CREATE TABLE mart.dim_employee (
        employee_key int NOT NULL CONSTRAINT PK_mart_dim_employee PRIMARY KEY,
        employee_id int NULL, employee_name nvarchar(255) NOT NULL, gender nvarchar(20) NOT NULL,
        hire_date date NULL, city_name nvarchar(255) NOT NULL, country_name nvarchar(255) NOT NULL
    );
    INSERT INTO mart.dim_employee (employee_key, employee_id, employee_name, gender, hire_date, city_name, country_name)
    VALUES (-1, NULL, N'Unknown', N'Không rõ', NULL, N'Unknown', N'Unknown');
    INSERT INTO mart.dim_employee (employee_key, employee_id, employee_name, gender, hire_date, city_name, country_name)
    SELECT CONVERT(int, ROW_NUMBER() OVER (ORDER BY e.employee_id)), e.employee_id,
        COALESCE(NULLIF(CONCAT_WS(N' ', e.first_name, e.last_name), N''), N'Unknown'),
        COALESCE(NULLIF(LTRIM(RTRIM(e.gender)), N''), N'Không rõ'),
        CONVERT(date, e.hire_date), COALESCE(ci.city_name, N'Unknown'), COALESCE(co.country_name, N'Unknown')
    FROM staging.employees e
    LEFT JOIN staging.cities ci ON ci.city_id = e.city_id
    LEFT JOIN staging.countries co ON co.country_id = ci.country_id;
    CREATE UNIQUE INDEX UX_mart_dim_employee_id ON mart.dim_employee(employee_id) WHERE employee_id IS NOT NULL;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

SELECT N'dim_date' AS dimension_name, COUNT_BIG(*) AS row_count FROM mart.dim_date
UNION ALL SELECT N'dim_product', COUNT_BIG(*) FROM mart.dim_product
UNION ALL SELECT N'dim_customer', COUNT_BIG(*) FROM mart.dim_customer
UNION ALL SELECT N'dim_employee', COUNT_BIG(*) FROM mart.dim_employee;
GO
