/*
P2 / 02a: rebuild staging dimensions from the immutable raw snapshot.
Run in database fmcg after sql/01_raw.sql has loaded all raw tables.
Raw columns and rows remain untouched. All source attributes are represented;
text fields are trimmed and empty strings become NULL. Country codes are internal.
*/
USE [fmcg];
SET NOCOUNT ON;
SET XACT_ABORT ON;

IF SCHEMA_ID(N'staging') IS NULL
    THROW 52000, 'Schema staging does not exist. Run sql/00_schemas.sql first.', 1;

IF OBJECT_ID(N'raw.categories', N'U') IS NULL
   OR OBJECT_ID(N'raw.cities', N'U') IS NULL
   OR OBJECT_ID(N'raw.countries', N'U') IS NULL
   OR OBJECT_ID(N'raw.customers', N'U') IS NULL
   OR OBJECT_ID(N'raw.employees', N'U') IS NULL
   OR OBJECT_ID(N'raw.products', N'U') IS NULL
    THROW 52001, 'One or more required raw dimension tables are missing.', 1;

BEGIN TRY
    BEGIN TRANSACTION;

    DROP TABLE IF EXISTS staging.sales;
    DROP TABLE IF EXISTS staging.customers;
    DROP TABLE IF EXISTS staging.employees;
    DROP TABLE IF EXISTS staging.products;
    DROP TABLE IF EXISTS staging.categories;
    DROP TABLE IF EXISTS staging.cities;
    DROP TABLE IF EXISTS staging.countries;

    SELECT
        c.category_id,
        NULLIF(LTRIM(RTRIM(c.category_name)), N'') AS category_name
    INTO staging.categories
    FROM raw.categories AS c;

    SELECT
        ci.city_id,
        NULLIF(LTRIM(RTRIM(ci.city_name)), N'') AS city_name,
        NULLIF(LTRIM(RTRIM(ci.zipcode)), N'') AS zipcode,
        ci.country_id
    INTO staging.cities
    FROM raw.cities AS ci;

    SELECT
        co.country_id,
        NULLIF(LTRIM(RTRIM(co.country_name)), N'') AS country_name,
        NULLIF(LTRIM(RTRIM(co.country_code)), N'') AS country_code
    INTO staging.countries
    FROM raw.countries AS co;

    ;WITH normalized_customers AS (
        SELECT
            c.customer_id,
            NULLIF(LTRIM(RTRIM(c.first_name)), N'') AS first_name,
            NULLIF(LTRIM(RTRIM(c.middle_initial)), N'') AS middle_initial,
            NULLIF(LTRIM(RTRIM(c.last_name)), N'') AS last_name,
            c.city_id,
            NULLIF(LTRIM(RTRIM(c.address)), N'') AS address
        FROM raw.customers AS c
    ), customer_profiles AS (
        SELECT
            n.*,
            COUNT_BIG(*) OVER (
                PARTITION BY n.first_name, n.middle_initial, n.last_name, n.city_id, n.address
            ) AS matching_profile_rows
        FROM normalized_customers AS n
    )
    SELECT
        p.customer_id,
        p.first_name,
        p.middle_initial,
        p.last_name,
        p.city_id,
        p.address,
        CONVERT(bit, CASE WHEN p.matching_profile_rows > 1 THEN 1 ELSE 0 END) AS is_duplicate_suspect
    INTO staging.customers
    FROM customer_profiles AS p;

    SELECT
        e.employee_id,
        NULLIF(LTRIM(RTRIM(e.first_name)), N'') AS first_name,
        NULLIF(LTRIM(RTRIM(e.middle_initial)), N'') AS middle_initial,
        NULLIF(LTRIM(RTRIM(e.last_name)), N'') AS last_name,
        TRY_CONVERT(date, e.birth_date) AS birth_date,
        e.gender AS gender_raw,
        CASE UPPER(NULLIF(LTRIM(RTRIM(e.gender)), N''))
            WHEN N'M' THEN N'Male'
            WHEN N'MALE' THEN N'Male'
            WHEN N'F' THEN N'Female'
            WHEN N'FEMALE' THEN N'Female'
            ELSE NULLIF(LTRIM(RTRIM(e.gender)), N'')
        END AS gender,
        e.city_id,
        TRY_CONVERT(datetime2(7), e.hire_date) AS hire_date
    INTO staging.employees
    FROM raw.employees AS e;

    SELECT
        p.product_id,
        NULLIF(LTRIM(RTRIM(p.product_name)), N'') AS product_name,
        TRY_CONVERT(decimal(12,4), p.price) AS price_raw,
        p.category_id,
        NULLIF(LTRIM(RTRIM(p.product_class)), N'') AS product_class,
        TRY_CONVERT(datetime2(7), p.modify_date) AS modify_date,
        NULLIF(LTRIM(RTRIM(p.resistant)), N'') AS resistant,
        NULLIF(LTRIM(RTRIM(p.is_allergic)), N'') AS is_allergic,
        p.vitality_days,
        CONVERT(bit, CASE WHEN p.price IS NULL OR p.price = 0 THEN 1 ELSE 0 END) AS is_price_missing_or_zero
    INTO staging.products
    FROM raw.products AS p;

    ALTER TABLE staging.categories
        ADD CONSTRAINT PK_staging_categories PRIMARY KEY CLUSTERED (category_id);
    ALTER TABLE staging.cities
        ADD CONSTRAINT PK_staging_cities PRIMARY KEY CLUSTERED (city_id);
    ALTER TABLE staging.countries
        ADD CONSTRAINT PK_staging_countries PRIMARY KEY CLUSTERED (country_id);
    ALTER TABLE staging.customers
        ADD CONSTRAINT PK_staging_customers PRIMARY KEY CLUSTERED (customer_id);
    ALTER TABLE staging.employees
        ADD CONSTRAINT PK_staging_employees PRIMARY KEY CLUSTERED (employee_id);
    ALTER TABLE staging.products
        ADD CONSTRAINT PK_staging_products PRIMARY KEY CLUSTERED (product_id);

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

SELECT N'staging dimensions rebuilt' AS result,
       N'Rows are retained; text is trimmed; customer duplicates are flagged, not merged.' AS details;
