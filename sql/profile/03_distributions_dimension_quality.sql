USE [fmcg];
SET NOCOUNT ON;

PRINT N'F. Sales volume and reported total_price by category';
SELECT c.category_id, c.category_name,
       COUNT_BIG(*) AS sales_lines,
       SUM(CONVERT(bigint, s.quantity)) AS reported_units,
       SUM(s.total_price) AS source_total_price_sum
FROM raw.sales AS s
JOIN raw.products AS p ON p.product_id = s.product_id
JOIN raw.categories AS c ON c.category_id = p.category_id
GROUP BY c.category_id, c.category_name
ORDER BY sales_lines DESC;

PRINT N'F. Sales volume by customer country';
SELECT country.country_id, country.country_name,
       COUNT_BIG(*) AS sales_lines,
       SUM(CONVERT(bigint, s.quantity)) AS reported_units,
       SUM(s.total_price) AS source_total_price_sum
FROM raw.sales AS s
JOIN raw.customers AS customer ON customer.customer_id = s.customer_id
JOIN raw.cities AS city ON city.city_id = customer.city_id
JOIN raw.countries AS country ON country.country_id = city.country_id
GROUP BY country.country_id, country.country_name
ORDER BY sales_lines DESC;

PRINT N'F. Sales volume by employee';
SELECT e.employee_id, e.first_name, e.last_name,
       COUNT_BIG(*) AS sales_lines,
       SUM(CONVERT(bigint, s.quantity)) AS reported_units,
       SUM(s.total_price) AS source_total_price_sum
FROM raw.sales AS s
JOIN raw.employees AS e ON e.employee_id = s.salesperson_id
GROUP BY e.employee_id, e.first_name, e.last_name
ORDER BY sales_lines DESC;

PRINT N'F. Top 20 products by sales lines and reported units';
SELECT TOP (20) p.product_id, p.product_name, p.price, c.category_name,
       COUNT_BIG(*) AS sales_lines,
       SUM(CONVERT(bigint, s.quantity)) AS reported_units,
       SUM(s.total_price) AS source_total_price_sum
FROM raw.sales AS s
JOIN raw.products AS p ON p.product_id = s.product_id
LEFT JOIN raw.categories AS c ON c.category_id = p.category_id
GROUP BY p.product_id, p.product_name, p.price, c.category_name
ORDER BY sales_lines DESC, reported_units DESC;

PRINT N'F. Top 20 customers by sales lines';
SELECT TOP (20) c.customer_id, c.first_name, c.last_name, c.city_id,
       COUNT_BIG(*) AS sales_lines,
       COUNT_BIG(*) AS distinct_transactions, -- A confirmed transaction_number is unique and non-null per sales row.
       SUM(CONVERT(bigint, s.quantity)) AS reported_units
FROM raw.sales AS s
JOIN raw.customers AS c ON c.customer_id = s.customer_id
GROUP BY c.customer_id, c.first_name, c.last_name, c.city_id
ORDER BY sales_lines DESC;

PRINT N'F. Distribution of sales lines per customer';
WITH customer_use AS (
    SELECT c.customer_id, COUNT_BIG(s.sales_id) AS sales_lines
    FROM raw.customers AS c
    LEFT JOIN raw.sales AS s ON s.customer_id = c.customer_id
    GROUP BY c.customer_id
)
SELECT sales_lines, COUNT_BIG(*) AS customers
FROM customer_use
GROUP BY sales_lines
ORDER BY sales_lines;

PRINT N'F. Distribution of sales lines per employee';
WITH employee_use AS (
    SELECT e.employee_id, COUNT_BIG(s.sales_id) AS sales_lines
    FROM raw.employees AS e
    LEFT JOIN raw.sales AS s ON s.salesperson_id = e.employee_id
    GROUP BY e.employee_id
)
SELECT sales_lines, COUNT_BIG(*) AS employees
FROM employee_use
GROUP BY sales_lines
ORDER BY sales_lines;

PRINT N'G. Duplicate product names and duplicate full product attributes';
WITH duplicate_product_names AS (
    SELECT product_name COLLATE Latin1_General_100_BIN2 AS product_name, COUNT_BIG(*) AS row_count
    FROM raw.products
    GROUP BY product_name COLLATE Latin1_General_100_BIN2
    HAVING COUNT_BIG(*) > 1
), duplicate_product_profiles AS (
    SELECT product_name COLLATE Latin1_General_100_BIN2 AS product_name,
           price, category_id, product_class, resistant, is_allergic, vitality_days,
           COUNT_BIG(*) AS row_count
    FROM raw.products
    GROUP BY product_name COLLATE Latin1_General_100_BIN2,
             price, category_id, product_class, resistant, is_allergic, vitality_days
    HAVING COUNT_BIG(*) > 1
)
SELECT N'duplicate product_name groups' AS duplicate_type,
       COUNT_BIG(*) AS duplicate_groups,
       COALESCE(SUM(row_count - 1), 0) AS excess_rows
FROM duplicate_product_names
UNION ALL
SELECT N'duplicate full product profiles', COUNT_BIG(*), COALESCE(SUM(row_count - 1), 0)
FROM duplicate_product_profiles;

PRINT N'G. Duplicate customer descriptive profiles';
WITH duplicate_customers AS (
    SELECT first_name COLLATE Latin1_General_100_BIN2 AS first_name,
           middle_initial COLLATE Latin1_General_100_BIN2 AS middle_initial,
           last_name COLLATE Latin1_General_100_BIN2 AS last_name,
           address COLLATE Latin1_General_100_BIN2 AS address,
           city_id,
           COUNT_BIG(*) AS row_count
    FROM raw.customers
    GROUP BY first_name COLLATE Latin1_General_100_BIN2,
             middle_initial COLLATE Latin1_General_100_BIN2,
             last_name COLLATE Latin1_General_100_BIN2,
             address COLLATE Latin1_General_100_BIN2,
             city_id
    HAVING COUNT_BIG(*) > 1
)
SELECT COUNT_BIG(*) AS duplicate_profile_groups,
       COALESCE(SUM(row_count - 1), 0) AS excess_customer_rows
FROM duplicate_customers;

PRINT N'G. Leading/trailing whitespace in text columns';
SELECT table_name, column_name, rows_checked, whitespace_rows,
       CONVERT(decimal(7,2), 100.0 * whitespace_rows / NULLIF(rows_checked, 0)) AS whitespace_pct
FROM (
    SELECT N'categories' AS table_name, N'category_name' AS column_name, COUNT_BIG(*) AS rows_checked,
           SUM(CONVERT(bigint, CASE WHEN category_name IS NOT NULL AND DATALENGTH(category_name) <> DATALENGTH(LTRIM(RTRIM(category_name))) THEN 1 ELSE 0 END)) AS whitespace_rows
    FROM raw.categories
    UNION ALL SELECT N'cities', N'city_name', COUNT_BIG(*), SUM(CONVERT(bigint, CASE WHEN city_name IS NOT NULL AND DATALENGTH(city_name) <> DATALENGTH(LTRIM(RTRIM(city_name))) THEN 1 ELSE 0 END)) FROM raw.cities
    UNION ALL SELECT N'cities', N'zipcode', COUNT_BIG(*), SUM(CONVERT(bigint, CASE WHEN zipcode IS NOT NULL AND DATALENGTH(zipcode) <> DATALENGTH(LTRIM(RTRIM(zipcode))) THEN 1 ELSE 0 END)) FROM raw.cities
    UNION ALL SELECT N'countries', N'country_name', COUNT_BIG(*), SUM(CONVERT(bigint, CASE WHEN country_name IS NOT NULL AND DATALENGTH(country_name) <> DATALENGTH(LTRIM(RTRIM(country_name))) THEN 1 ELSE 0 END)) FROM raw.countries
    UNION ALL SELECT N'countries', N'country_code', COUNT_BIG(*), SUM(CONVERT(bigint, CASE WHEN country_code IS NOT NULL AND DATALENGTH(country_code) <> DATALENGTH(LTRIM(RTRIM(country_code))) THEN 1 ELSE 0 END)) FROM raw.countries
    UNION ALL SELECT N'customers', N'first_name', COUNT_BIG(*), SUM(CONVERT(bigint, CASE WHEN first_name IS NOT NULL AND DATALENGTH(first_name) <> DATALENGTH(LTRIM(RTRIM(first_name))) THEN 1 ELSE 0 END)) FROM raw.customers
    UNION ALL SELECT N'customers', N'middle_initial', COUNT_BIG(*), SUM(CONVERT(bigint, CASE WHEN middle_initial IS NOT NULL AND DATALENGTH(middle_initial) <> DATALENGTH(LTRIM(RTRIM(middle_initial))) THEN 1 ELSE 0 END)) FROM raw.customers
    UNION ALL SELECT N'customers', N'last_name', COUNT_BIG(*), SUM(CONVERT(bigint, CASE WHEN last_name IS NOT NULL AND DATALENGTH(last_name) <> DATALENGTH(LTRIM(RTRIM(last_name))) THEN 1 ELSE 0 END)) FROM raw.customers
    UNION ALL SELECT N'customers', N'address', COUNT_BIG(*), SUM(CONVERT(bigint, CASE WHEN address IS NOT NULL AND DATALENGTH(address) <> DATALENGTH(LTRIM(RTRIM(address))) THEN 1 ELSE 0 END)) FROM raw.customers
    UNION ALL SELECT N'employees', N'first_name', COUNT_BIG(*), SUM(CONVERT(bigint, CASE WHEN first_name IS NOT NULL AND DATALENGTH(first_name) <> DATALENGTH(LTRIM(RTRIM(first_name))) THEN 1 ELSE 0 END)) FROM raw.employees
    UNION ALL SELECT N'employees', N'middle_initial', COUNT_BIG(*), SUM(CONVERT(bigint, CASE WHEN middle_initial IS NOT NULL AND DATALENGTH(middle_initial) <> DATALENGTH(LTRIM(RTRIM(middle_initial))) THEN 1 ELSE 0 END)) FROM raw.employees
    UNION ALL SELECT N'employees', N'last_name', COUNT_BIG(*), SUM(CONVERT(bigint, CASE WHEN last_name IS NOT NULL AND DATALENGTH(last_name) <> DATALENGTH(LTRIM(RTRIM(last_name))) THEN 1 ELSE 0 END)) FROM raw.employees
    UNION ALL SELECT N'employees', N'gender', COUNT_BIG(*), SUM(CONVERT(bigint, CASE WHEN gender IS NOT NULL AND DATALENGTH(gender) <> DATALENGTH(LTRIM(RTRIM(gender))) THEN 1 ELSE 0 END)) FROM raw.employees
    UNION ALL SELECT N'products', N'product_name', COUNT_BIG(*), SUM(CONVERT(bigint, CASE WHEN product_name IS NOT NULL AND DATALENGTH(product_name) <> DATALENGTH(LTRIM(RTRIM(product_name))) THEN 1 ELSE 0 END)) FROM raw.products
    UNION ALL SELECT N'products', N'product_class', COUNT_BIG(*), SUM(CONVERT(bigint, CASE WHEN product_class IS NOT NULL AND DATALENGTH(product_class) <> DATALENGTH(LTRIM(RTRIM(product_class))) THEN 1 ELSE 0 END)) FROM raw.products
    UNION ALL SELECT N'products', N'resistant', COUNT_BIG(*), SUM(CONVERT(bigint, CASE WHEN resistant IS NOT NULL AND DATALENGTH(resistant) <> DATALENGTH(LTRIM(RTRIM(resistant))) THEN 1 ELSE 0 END)) FROM raw.products
    UNION ALL SELECT N'products', N'is_allergic', COUNT_BIG(*), SUM(CONVERT(bigint, CASE WHEN is_allergic IS NOT NULL AND DATALENGTH(is_allergic) <> DATALENGTH(LTRIM(RTRIM(is_allergic))) THEN 1 ELSE 0 END)) FROM raw.products
    UNION ALL SELECT N'sales', N'transaction_number', COUNT_BIG(*), SUM(CONVERT(bigint, CASE WHEN transaction_number IS NOT NULL AND DATALENGTH(transaction_number) <> DATALENGTH(LTRIM(RTRIM(transaction_number))) THEN 1 ELSE 0 END)) FROM raw.sales
) AS whitespace_profile
ORDER BY table_name, column_name;

PRINT N'G. Case/space-sensitive versus database-collation distinct counts';
SELECT attribute_name,
       COUNT(DISTINCT attribute_value) AS distinct_under_database_collation,
       COUNT(DISTINCT attribute_value COLLATE Latin1_General_100_BIN2) AS binary_distinct_values
FROM (
    SELECT N'employee.gender' AS attribute_name, gender AS attribute_value FROM raw.employees WHERE gender IS NOT NULL
    UNION ALL SELECT N'product.product_class', product_class FROM raw.products WHERE product_class IS NOT NULL
    UNION ALL SELECT N'product.resistant', resistant FROM raw.products WHERE resistant IS NOT NULL
    UNION ALL SELECT N'product.is_allergic', is_allergic FROM raw.products WHERE is_allergic IS NOT NULL
    UNION ALL SELECT N'category.category_name', category_name FROM raw.categories WHERE category_name IS NOT NULL
    UNION ALL SELECT N'country.country_name', country_name FROM raw.countries WHERE country_name IS NOT NULL
    UNION ALL SELECT N'country.country_code', country_code FROM raw.countries WHERE country_code IS NOT NULL
) AS text_values
GROUP BY attribute_name
ORDER BY attribute_name;

PRINT N'G. City-country mapping counts; factual correctness requires an external reference';
SELECT country.country_name, city.city_name, COUNT_BIG(*) AS city_rows
FROM raw.cities AS city
LEFT JOIN raw.countries AS country ON country.country_id = city.country_id
GROUP BY country.country_name, city.city_name
ORDER BY country.country_name, city.city_name;
