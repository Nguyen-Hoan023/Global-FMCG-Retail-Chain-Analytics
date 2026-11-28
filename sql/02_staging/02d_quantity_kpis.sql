/*
P2 / 02d: quantity KPIs and selected ad hoc requests.
No revenue calculation is included. All sales metrics use staging flags.
Basket/customer-return measures use the documented (customer_id, sales_day)
proxy because transaction_number is unique on each source row in this snapshot.
*/
USE [fmcg];
SET NOCOUNT ON;

IF OBJECT_ID(N'staging.sales', N'U') IS NULL
   OR OBJECT_ID(N'staging.products', N'U') IS NULL
   OR OBJECT_ID(N'staging.categories', N'U') IS NULL
   OR OBJECT_ID(N'staging.customers', N'U') IS NULL
   OR OBJECT_ID(N'staging.cities', N'U') IS NULL
   OR OBJECT_ID(N'staging.countries', N'U') IS NULL
   OR OBJECT_ID(N'staging.employees', N'U') IS NULL
    THROW 52030, 'Staging tables are missing. Run 02a and 02b first.', 1;

DECLARE @as_of_date date = (
    SELECT MAX(sales_day)
    FROM staging.sales
    WHERE is_date_in_range = 1
);

PRINT N'P2 quantity KPIs - revenue is intentionally excluded';
SELECT
    COUNT_BIG(*) AS sales_lines,
    SUM(CONVERT(decimal(38,0), CASE WHEN is_quantity_valid = 1 THEN quantity ELSE 0 END)) AS valid_units_sold,
    SUM(CONVERT(bigint, CASE WHEN is_quantity_valid = 0 THEN 1 ELSE 0 END)) AS invalid_quantity_lines,
    SUM(CONVERT(bigint, CASE WHEN product_key_status <> 'ok' THEN 1 ELSE 0 END)) AS lines_without_valid_product,
    SUM(CONVERT(bigint, CASE WHEN customer_key_status <> 'ok' THEN 1 ELSE 0 END)) AS lines_without_valid_customer,
    SUM(CONVERT(bigint, CASE WHEN employee_key_status <> 'ok' THEN 1 ELSE 0 END)) AS lines_without_valid_employee,
    SUM(CONVERT(bigint, CASE WHEN is_date_in_range = 0 THEN 1 ELSE 0 END)) AS lines_without_in_range_date,
    COUNT(DISTINCT CASE WHEN customer_key_status = 'ok' THEN customer_id END) AS customers_with_sales,
    COUNT(DISTINCT CASE WHEN product_key_status = 'ok' THEN product_id END) AS skus_with_sales
FROM staging.sales;

PRINT N'Q2 - category catalog size';
SELECT
    c.category_name,
    COUNT_BIG(p.product_id) AS sku_count
FROM staging.categories AS c
LEFT JOIN staging.products AS p
    ON p.category_id = c.category_id
GROUP BY c.category_id, c.category_name
ORDER BY c.category_name;

PRINT N'Q3 - top cities by customer master count (internal geography)';
SELECT TOP (10)
    ci.city_name,
    co.country_name,
    COUNT_BIG(*) AS customers
FROM staging.customers AS cu
INNER JOIN staging.cities AS ci
    ON ci.city_id = cu.city_id
LEFT JOIN staging.countries AS co
    ON co.country_id = ci.country_id
GROUP BY ci.city_id, ci.city_name, co.country_name
ORDER BY customers DESC, ci.city_name;

PRINT N'Q4 - employee count by normalized gender (SQL-only request)';
SELECT
    COALESCE(gender, N'Unknown') AS gender,
    COUNT_BIG(*) AS employees,
    CONVERT(decimal(5,2), 100.0 * COUNT_BIG(*) / NULLIF(SUM(COUNT_BIG(*)) OVER (), 0)) AS pct_of_employees
FROM staging.employees
GROUP BY gender
ORDER BY employees DESC, gender;

PRINT N'Q6 - top 5 products per category by valid units sold';
;WITH product_units AS (
    SELECT
        c.category_id,
        c.category_name,
        p.product_id,
        p.product_name,
        SUM(CONVERT(decimal(38,0), s.quantity)) AS units_sold
    FROM staging.sales AS s
    INNER JOIN staging.products AS p
        ON p.product_id = s.product_id
       AND s.product_key_status = 'ok'
    INNER JOIN staging.categories AS c
        ON c.category_id = p.category_id
    WHERE s.is_quantity_valid = 1
    GROUP BY c.category_id, c.category_name, p.product_id, p.product_name
), ranked AS (
    SELECT
        category_name,
        product_id,
        product_name,
        units_sold,
        ROW_NUMBER() OVER (
            PARTITION BY category_id
            ORDER BY units_sold DESC, product_id
        ) AS rank_in_category
    FROM product_units
)
SELECT category_name, product_id, product_name, units_sold, rank_in_category
FROM ranked
WHERE rank_in_category <= 5
ORDER BY category_name, rank_in_category;

PRINT N'Q8 - repeat vs one-time customers by customer-day basket proxy';
;WITH baskets AS (
    SELECT
        s.customer_id,
        s.sales_day,
        COUNT_BIG(*) AS sales_lines,
        SUM(CONVERT(decimal(38,0), CASE WHEN s.is_quantity_valid = 1 THEN s.quantity ELSE 0 END)) AS units_sold
    FROM staging.sales AS s
    WHERE s.customer_key_status = 'ok'
      AND s.sales_day IS NOT NULL
      AND s.is_date_in_range = 1
    GROUP BY s.customer_id, s.sales_day
), customer_activity AS (
    SELECT customer_id, COUNT_BIG(*) AS proxy_baskets
    FROM baskets
    GROUP BY customer_id
), customer_groups AS (
    SELECT
        CASE WHEN proxy_baskets >= 2 THEN N'Repeat customer (2+ customer-days)'
             ELSE N'One-time customer (1 customer-day)' END AS customer_type,
        COUNT_BIG(*) AS customers
    FROM customer_activity
    GROUP BY CASE WHEN proxy_baskets >= 2 THEN N'Repeat customer (2+ customer-days)'
                  ELSE N'One-time customer (1 customer-day)' END
)
SELECT
    customer_type,
    customers,
    CONVERT(decimal(6,2), 100.0 * customers / NULLIF(SUM(customers) OVER (), 0)) AS pct_of_customers
FROM customer_groups
ORDER BY customer_type;

;WITH baskets AS (
    SELECT
        s.customer_id,
        s.sales_day,
        COUNT_BIG(*) AS sales_lines,
        SUM(CONVERT(decimal(38,0), CASE WHEN s.is_quantity_valid = 1 THEN s.quantity ELSE 0 END)) AS units_sold
    FROM staging.sales AS s
    WHERE s.customer_key_status = 'ok'
      AND s.sales_day IS NOT NULL
      AND s.is_date_in_range = 1
    GROUP BY s.customer_id, s.sales_day
)
SELECT
    COUNT_BIG(*) AS proxy_customer_day_baskets,
    COUNT_BIG(DISTINCT customer_id) AS customers_with_a_proxy_basket,
    SUM(sales_lines) AS sales_lines_in_proxy_baskets,
    SUM(units_sold) AS valid_units_in_proxy_baskets,
    CONVERT(decimal(18,4), AVG(CONVERT(decimal(18,4), sales_lines))) AS avg_lines_per_proxy_basket,
    CONVERT(decimal(18,4), AVG(CONVERT(decimal(18,4), units_sold))) AS avg_units_per_proxy_basket
FROM baskets;

PRINT N'Q9 - employee tenure by gender at the actual last sales date (SQL-only request)';
SELECT
    COALESCE(e.gender, N'Unknown') AS gender,
    COUNT_BIG(*) AS employees_with_hire_date,
    CONVERT(decimal(12,1), AVG(CONVERT(decimal(12,2), DATEDIFF(day, CONVERT(date, e.hire_date), @as_of_date)))) AS avg_days_employed,
    CONVERT(decimal(10,2), AVG(CONVERT(decimal(12,4), DATEDIFF(day, CONVERT(date, e.hire_date), @as_of_date)) / 365.25)) AS avg_years_employed,
    MIN(CONVERT(date, e.hire_date)) AS earliest_hire_date,
    MAX(CONVERT(date, e.hire_date)) AS latest_hire_date,
    @as_of_date AS as_of_date
FROM staging.employees AS e
WHERE e.hire_date IS NOT NULL
GROUP BY e.gender
ORDER BY avg_days_employed DESC;

PRINT N'Q10 - all catalog products with no valid sales line in this snapshot';
SELECT
    p.product_id,
    p.product_name,
    c.category_name,
    p.price_raw AS price_raw
FROM staging.products AS p
LEFT JOIN staging.categories AS c
    ON c.category_id = p.category_id
LEFT JOIN staging.sales AS s
    ON s.product_id = p.product_id
   AND s.product_key_status = 'ok'
WHERE s.sales_id IS NULL
ORDER BY c.category_name, p.product_name;

SELECT
    COUNT_BIG(*) AS catalog_skus,
    SUM(CONVERT(bigint, CASE WHEN s.product_id IS NULL THEN 1 ELSE 0 END)) AS zombie_skus_in_snapshot
FROM staging.products AS p
LEFT JOIN (
    SELECT DISTINCT product_id
    FROM staging.sales
    WHERE product_key_status = 'ok'
) AS s
    ON s.product_id = p.product_id;

PRINT N'Q15 omitted: transaction_number has one row per code; customer-day product pairs would be a proxy, not verified co-purchases.';
