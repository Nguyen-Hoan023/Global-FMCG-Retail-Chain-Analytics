/*
P2 / 02c: reconciliation and quality checks after 02a and 02b.
Read-only. Any row loss, duplication, conversion loss or metric mismatch throws.
*/
USE [fmcg];
SET NOCOUNT ON;

IF OBJECT_ID(N'staging.sales', N'U') IS NULL
   OR OBJECT_ID(N'staging.categories', N'U') IS NULL
   OR OBJECT_ID(N'staging.cities', N'U') IS NULL
   OR OBJECT_ID(N'staging.countries', N'U') IS NULL
   OR OBJECT_ID(N'staging.customers', N'U') IS NULL
   OR OBJECT_ID(N'staging.employees', N'U') IS NULL
   OR OBJECT_ID(N'staging.products', N'U') IS NULL
    THROW 52020, 'One or more staging tables are missing. Run 02a and 02b first.', 1;

DECLARE @row_checks TABLE (
    table_name sysname NOT NULL,
    raw_rows bigint NOT NULL,
    staging_rows bigint NOT NULL
);

INSERT INTO @row_checks (table_name, raw_rows, staging_rows)
SELECT N'categories', (SELECT COUNT_BIG(*) FROM raw.categories), (SELECT COUNT_BIG(*) FROM staging.categories)
UNION ALL SELECT N'cities', (SELECT COUNT_BIG(*) FROM raw.cities), (SELECT COUNT_BIG(*) FROM staging.cities)
UNION ALL SELECT N'countries', (SELECT COUNT_BIG(*) FROM raw.countries), (SELECT COUNT_BIG(*) FROM staging.countries)
UNION ALL SELECT N'customers', (SELECT COUNT_BIG(*) FROM raw.customers), (SELECT COUNT_BIG(*) FROM staging.customers)
UNION ALL SELECT N'employees', (SELECT COUNT_BIG(*) FROM raw.employees), (SELECT COUNT_BIG(*) FROM staging.employees)
UNION ALL SELECT N'products', (SELECT COUNT_BIG(*) FROM raw.products), (SELECT COUNT_BIG(*) FROM staging.products)
UNION ALL SELECT N'sales', (SELECT COUNT_BIG(*) FROM raw.sales), (SELECT COUNT_BIG(*) FROM staging.sales);

SELECT table_name, raw_rows, staging_rows,
       CASE WHEN raw_rows = staging_rows THEN 'OK' ELSE 'FAIL' END AS status
FROM @row_checks
ORDER BY table_name;

DECLARE @sum_checks TABLE (
    metric_name nvarchar(100) NOT NULL,
    raw_value decimal(38,0) NOT NULL,
    staging_value decimal(38,0) NOT NULL
);

INSERT INTO @sum_checks (metric_name, raw_value, staging_value)
SELECT N'SUM(quantity), all rows',
       (SELECT COALESCE(SUM(CONVERT(decimal(38,0), quantity)), 0) FROM raw.sales),
       (SELECT COALESCE(SUM(CONVERT(decimal(38,0), quantity)), 0) FROM staging.sales)
UNION ALL
SELECT N'SUM(quantity), valid rows',
       (SELECT COALESCE(SUM(CONVERT(decimal(38,0), quantity)), 0) FROM raw.sales WHERE quantity IS NOT NULL AND quantity > 0),
       (SELECT COALESCE(SUM(CONVERT(decimal(38,0), quantity)), 0) FROM staging.sales WHERE is_quantity_valid = 1);

SELECT metric_name, raw_value, staging_value,
       CASE WHEN raw_value = staging_value THEN 'OK' ELSE 'FAIL' END AS status
FROM @sum_checks;

DECLARE @key_checks TABLE (table_name sysname NOT NULL, duplicate_keys bigint NOT NULL);
INSERT INTO @key_checks (table_name, duplicate_keys)
SELECT N'categories', COUNT_BIG(*) - COUNT_BIG(DISTINCT category_id) FROM staging.categories
UNION ALL SELECT N'cities', COUNT_BIG(*) - COUNT_BIG(DISTINCT city_id) FROM staging.cities
UNION ALL SELECT N'countries', COUNT_BIG(*) - COUNT_BIG(DISTINCT country_id) FROM staging.countries
UNION ALL SELECT N'customers', COUNT_BIG(*) - COUNT_BIG(DISTINCT customer_id) FROM staging.customers
UNION ALL SELECT N'employees', COUNT_BIG(*) - COUNT_BIG(DISTINCT employee_id) FROM staging.employees
UNION ALL SELECT N'products', COUNT_BIG(*) - COUNT_BIG(DISTINCT product_id) FROM staging.products
UNION ALL SELECT N'sales', COUNT_BIG(*) - COUNT_BIG(DISTINCT sales_id) FROM staging.sales;

SELECT table_name, duplicate_keys,
       CASE WHEN duplicate_keys = 0 THEN 'OK' ELSE 'FAIL' END AS status
FROM @key_checks
ORDER BY table_name;

DECLARE @flag_checks TABLE (
    flag_name nvarchar(100) NOT NULL,
    raw_expected bigint NOT NULL,
    staging_count bigint NOT NULL
);

INSERT INTO @flag_checks (flag_name, raw_expected, staging_count)
SELECT N'quantity invalid',
       (SELECT COUNT_BIG(*) FROM raw.sales WHERE quantity IS NULL OR quantity <= 0),
       (SELECT COUNT_BIG(*) FROM staging.sales WHERE is_quantity_valid = 0)
UNION ALL
SELECT N'product key missing',
       (SELECT COUNT_BIG(*) FROM raw.sales WHERE product_id IS NULL),
       (SELECT COUNT_BIG(*) FROM staging.sales WHERE product_key_status = 'missing')
UNION ALL
SELECT N'product key orphan',
       (SELECT COUNT_BIG(*) FROM raw.sales s LEFT JOIN raw.products p ON p.product_id = s.product_id WHERE s.product_id IS NOT NULL AND p.product_id IS NULL),
       (SELECT COUNT_BIG(*) FROM staging.sales WHERE product_key_status = 'orphan')
UNION ALL
SELECT N'customer key missing',
       (SELECT COUNT_BIG(*) FROM raw.sales WHERE customer_id IS NULL),
       (SELECT COUNT_BIG(*) FROM staging.sales WHERE customer_key_status = 'missing')
UNION ALL
SELECT N'customer key orphan',
       (SELECT COUNT_BIG(*) FROM raw.sales s LEFT JOIN raw.customers c ON c.customer_id = s.customer_id WHERE s.customer_id IS NOT NULL AND c.customer_id IS NULL),
       (SELECT COUNT_BIG(*) FROM staging.sales WHERE customer_key_status = 'orphan')
UNION ALL
SELECT N'employee key missing',
       (SELECT COUNT_BIG(*) FROM raw.sales WHERE salesperson_id IS NULL),
       (SELECT COUNT_BIG(*) FROM staging.sales WHERE employee_key_status = 'missing')
UNION ALL
SELECT N'employee key orphan',
       (SELECT COUNT_BIG(*) FROM raw.sales s LEFT JOIN raw.employees e ON e.employee_id = s.salesperson_id WHERE s.salesperson_id IS NOT NULL AND e.employee_id IS NULL),
       (SELECT COUNT_BIG(*) FROM staging.sales WHERE employee_key_status = 'orphan')
UNION ALL
SELECT N'discount outside 0-1 or NULL',
       (SELECT COUNT_BIG(*) FROM raw.sales WHERE discount IS NULL OR discount < 0 OR discount > 1),
       (SELECT COUNT_BIG(*) FROM staging.sales WHERE is_discount_in_0_1 = 0)
UNION ALL
SELECT N'date NULL or outside snapshot',
       (SELECT COUNT_BIG(*) FROM raw.sales WHERE sales_date IS NULL OR sales_date < '20180101' OR sales_date >= '20180510'),
       (SELECT COUNT_BIG(*) FROM staging.sales WHERE is_date_in_range = 0);

SELECT flag_name, raw_expected, staging_count,
       CASE WHEN raw_expected = staging_count THEN 'OK' ELSE 'FAIL' END AS status
FROM @flag_checks
ORDER BY flag_name;

DECLARE @conversion_checks TABLE (conversion_check nvarchar(100) NOT NULL, new_nulls bigint NOT NULL);
INSERT INTO @conversion_checks (conversion_check, new_nulls)
SELECT N'sales.sales_date', COUNT_BIG(*)
FROM raw.sales r JOIN staging.sales s ON s.sales_id = r.sales_id
WHERE r.sales_date IS NOT NULL AND s.sales_date IS NULL
UNION ALL
SELECT N'sales.sales_day', COUNT_BIG(*)
FROM raw.sales r JOIN staging.sales s ON s.sales_id = r.sales_id
WHERE r.sales_date IS NOT NULL AND s.sales_day IS NULL
UNION ALL
SELECT N'products.price_raw', COUNT_BIG(*)
FROM raw.products r JOIN staging.products s ON s.product_id = r.product_id
WHERE r.price IS NOT NULL AND s.price_raw IS NULL
UNION ALL
SELECT N'products.modify_date', COUNT_BIG(*)
FROM raw.products r JOIN staging.products s ON s.product_id = r.product_id
WHERE r.modify_date IS NOT NULL AND s.modify_date IS NULL
UNION ALL
SELECT N'employees.birth_date', COUNT_BIG(*)
FROM raw.employees r JOIN staging.employees s ON s.employee_id = r.employee_id
WHERE r.birth_date IS NOT NULL AND s.birth_date IS NULL
UNION ALL
SELECT N'employees.hire_date', COUNT_BIG(*)
FROM raw.employees r JOIN staging.employees s ON s.employee_id = r.employee_id
WHERE r.hire_date IS NOT NULL AND s.hire_date IS NULL;

SELECT conversion_check, new_nulls,
       CASE WHEN new_nulls = 0 THEN 'OK' ELSE 'FAIL' END AS status
FROM @conversion_checks;

/* Filter NULL dates explicitly so SQL Server does not emit aggregate warnings. */
DECLARE @raw_min_date datetime2(7) = (SELECT MIN(sales_date) FROM raw.sales WHERE sales_date IS NOT NULL);
DECLARE @raw_max_date datetime2(7) = (SELECT MAX(sales_date) FROM raw.sales WHERE sales_date IS NOT NULL);
DECLARE @stg_min_date datetime2(7) = (SELECT MIN(sales_date) FROM staging.sales WHERE sales_date IS NOT NULL);
DECLARE @stg_max_date datetime2(7) = (SELECT MAX(sales_date) FROM staging.sales WHERE sales_date IS NOT NULL);

SELECT @raw_min_date AS raw_min_sales_date,
       @stg_min_date AS staging_min_sales_date,
       @raw_max_date AS raw_max_sales_date,
       @stg_max_date AS staging_max_sales_date,
       CASE WHEN (@raw_min_date = @stg_min_date OR (@raw_min_date IS NULL AND @stg_min_date IS NULL))
                  AND (@raw_max_date = @stg_max_date OR (@raw_max_date IS NULL AND @stg_max_date IS NULL))
            THEN 'OK' ELSE 'FAIL' END AS status;

DECLARE @bridge_raw_rows bigint = (
    SELECT COUNT_BIG(*)
    FROM raw.sales s
    INNER JOIN raw.products p ON p.product_id = s.product_id
);
DECLARE @bridge_staging_rows bigint = (
    SELECT COUNT_BIG(*) FROM staging.sales WHERE product_key_status = 'ok'
);
DECLARE @bridge_raw_units decimal(38,0) = (
    SELECT COALESCE(SUM(CONVERT(decimal(38,0), s.quantity)), 0)
    FROM raw.sales s
    INNER JOIN raw.products p ON p.product_id = s.product_id
);
DECLARE @bridge_staging_units decimal(38,0) = (
    SELECT COALESCE(SUM(CONVERT(decimal(38,0), quantity)), 0)
    FROM staging.sales
    WHERE product_key_status = 'ok'
);

SELECT @bridge_raw_rows AS raw_inner_join_rows,
       @bridge_staging_rows AS staging_product_ok_rows,
       @bridge_raw_units AS raw_inner_join_quantity,
       @bridge_staging_units AS staging_product_ok_quantity,
       CASE WHEN @bridge_raw_rows = @bridge_staging_rows
                  AND @bridge_raw_units = @bridge_staging_units
            THEN 'OK' ELSE 'FAIL' END AS status;

IF EXISTS (SELECT 1 FROM @row_checks WHERE raw_rows <> staging_rows)
   OR EXISTS (SELECT 1 FROM @sum_checks WHERE raw_value <> staging_value)
   OR EXISTS (SELECT 1 FROM @key_checks WHERE duplicate_keys <> 0)
   OR EXISTS (SELECT 1 FROM @flag_checks WHERE raw_expected <> staging_count)
   OR EXISTS (SELECT 1 FROM @conversion_checks WHERE new_nulls <> 0)
   OR NOT ((@raw_min_date = @stg_min_date OR (@raw_min_date IS NULL AND @stg_min_date IS NULL))
       AND (@raw_max_date = @stg_max_date OR (@raw_max_date IS NULL AND @stg_max_date IS NULL)))
   OR @bridge_raw_rows <> @bridge_staging_rows
   OR @bridge_raw_units <> @bridge_staging_units
    THROW 52021, 'Staging reconciliation failed. Review the result sets above before continuing.', 1;

SELECT N'All staging checks passed' AS result;
