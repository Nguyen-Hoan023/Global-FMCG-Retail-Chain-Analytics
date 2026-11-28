USE [fmcg];
SET NOCOUNT ON;

PRINT N'A. Sales grain and transaction shape';
WITH transaction_sizes AS (
    SELECT transaction_number, COUNT_BIG(*) AS line_count
    FROM raw.sales
    GROUP BY transaction_number
)
SELECT
    CASE WHEN GROUPING(line_count) = 1 THEN N'TOTAL' ELSE N'LINES_PER_TRANSACTION' END AS result_row,
    line_count,
    SUM(CONVERT(bigint, CASE WHEN transaction_number IS NOT NULL THEN 1 ELSE 0 END)) AS transactions_at_line_count,
    SUM(CASE WHEN transaction_number IS NOT NULL THEN line_count ELSE 0 END) AS sales_lines_at_line_count,
    SUM(CASE WHEN transaction_number IS NULL THEN line_count ELSE 0 END) AS null_transaction_number_rows,
    SUM(line_count) AS all_sales_rows,
    SUM(CONVERT(bigint, CASE WHEN transaction_number IS NOT NULL THEN 1 ELSE 0 END)) AS distinct_nonnull_transactions
FROM transaction_sizes
GROUP BY GROUPING SETS ((line_count), ())
HAVING GROUPING(line_count) = 1
    OR SUM(CONVERT(bigint, CASE WHEN transaction_number IS NOT NULL THEN 1 ELSE 0 END)) > 0
ORDER BY GROUPING(line_count) DESC, line_count;

WITH transaction_product AS (
    SELECT transaction_number, product_id, COUNT_BIG(*) AS row_count
    FROM raw.sales
    WHERE transaction_number IS NOT NULL
    GROUP BY transaction_number, product_id
    HAVING COUNT_BIG(*) > 1
)
SELECT
    COUNT_BIG(*) AS duplicate_transaction_product_groups,
    COALESCE(SUM(row_count - 1), 0) AS excess_rows_in_duplicate_groups,
    COALESCE(MAX(row_count), 0) AS largest_duplicate_group
FROM transaction_product;

PRINT N'B. Null profile for all 41 catalog columns';
SELECT
    N'sales' AS table_name,
    n.column_name,
    COUNT_BIG(*) AS rows_checked,
    SUM(n.is_null) AS null_rows,
    CONVERT(decimal(7,2), 100.0 * SUM(n.is_null) / NULLIF(COUNT_BIG(*), 0)) AS null_pct
FROM raw.sales AS s
CROSS APPLY (VALUES
    (N'sales_id', CONVERT(bigint, CASE WHEN s.sales_id IS NULL THEN 1 ELSE 0 END)),
    (N'salesperson_id', CONVERT(bigint, CASE WHEN s.salesperson_id IS NULL THEN 1 ELSE 0 END)),
    (N'customer_id', CONVERT(bigint, CASE WHEN s.customer_id IS NULL THEN 1 ELSE 0 END)),
    (N'product_id', CONVERT(bigint, CASE WHEN s.product_id IS NULL THEN 1 ELSE 0 END)),
    (N'quantity', CONVERT(bigint, CASE WHEN s.quantity IS NULL THEN 1 ELSE 0 END)),
    (N'discount', CONVERT(bigint, CASE WHEN s.discount IS NULL THEN 1 ELSE 0 END)),
    (N'total_price', CONVERT(bigint, CASE WHEN s.total_price IS NULL THEN 1 ELSE 0 END)),
    (N'sales_date', CONVERT(bigint, CASE WHEN s.sales_date IS NULL THEN 1 ELSE 0 END)),
    (N'transaction_number', CONVERT(bigint, CASE WHEN s.transaction_number IS NULL THEN 1 ELSE 0 END))
) AS n(column_name, is_null)
GROUP BY n.column_name

UNION ALL

SELECT N'categories', n.column_name, COUNT_BIG(*), SUM(n.is_null),
       CONVERT(decimal(7,2), 100.0 * SUM(n.is_null) / NULLIF(COUNT_BIG(*), 0))
FROM raw.categories AS t
CROSS APPLY (VALUES
    (N'category_id', CONVERT(bigint, CASE WHEN t.category_id IS NULL THEN 1 ELSE 0 END)),
    (N'category_name', CONVERT(bigint, CASE WHEN t.category_name IS NULL THEN 1 ELSE 0 END))
) AS n(column_name, is_null)
GROUP BY n.column_name

UNION ALL

SELECT N'cities', n.column_name, COUNT_BIG(*), SUM(n.is_null),
       CONVERT(decimal(7,2), 100.0 * SUM(n.is_null) / NULLIF(COUNT_BIG(*), 0))
FROM raw.cities AS t
CROSS APPLY (VALUES
    (N'city_id', CONVERT(bigint, CASE WHEN t.city_id IS NULL THEN 1 ELSE 0 END)),
    (N'city_name', CONVERT(bigint, CASE WHEN t.city_name IS NULL THEN 1 ELSE 0 END)),
    (N'zipcode', CONVERT(bigint, CASE WHEN t.zipcode IS NULL THEN 1 ELSE 0 END)),
    (N'country_id', CONVERT(bigint, CASE WHEN t.country_id IS NULL THEN 1 ELSE 0 END))
) AS n(column_name, is_null)
GROUP BY n.column_name

UNION ALL

SELECT N'countries', n.column_name, COUNT_BIG(*), SUM(n.is_null),
       CONVERT(decimal(7,2), 100.0 * SUM(n.is_null) / NULLIF(COUNT_BIG(*), 0))
FROM raw.countries AS t
CROSS APPLY (VALUES
    (N'country_id', CONVERT(bigint, CASE WHEN t.country_id IS NULL THEN 1 ELSE 0 END)),
    (N'country_name', CONVERT(bigint, CASE WHEN t.country_name IS NULL THEN 1 ELSE 0 END)),
    (N'country_code', CONVERT(bigint, CASE WHEN t.country_code IS NULL THEN 1 ELSE 0 END))
) AS n(column_name, is_null)
GROUP BY n.column_name

UNION ALL

SELECT N'customers', n.column_name, COUNT_BIG(*), SUM(n.is_null),
       CONVERT(decimal(7,2), 100.0 * SUM(n.is_null) / NULLIF(COUNT_BIG(*), 0))
FROM raw.customers AS t
CROSS APPLY (VALUES
    (N'customer_id', CONVERT(bigint, CASE WHEN t.customer_id IS NULL THEN 1 ELSE 0 END)),
    (N'first_name', CONVERT(bigint, CASE WHEN t.first_name IS NULL THEN 1 ELSE 0 END)),
    (N'middle_initial', CONVERT(bigint, CASE WHEN t.middle_initial IS NULL THEN 1 ELSE 0 END)),
    (N'last_name', CONVERT(bigint, CASE WHEN t.last_name IS NULL THEN 1 ELSE 0 END)),
    (N'city_id', CONVERT(bigint, CASE WHEN t.city_id IS NULL THEN 1 ELSE 0 END)),
    (N'address', CONVERT(bigint, CASE WHEN t.address IS NULL THEN 1 ELSE 0 END))
) AS n(column_name, is_null)
GROUP BY n.column_name

UNION ALL

SELECT N'employees', n.column_name, COUNT_BIG(*), SUM(n.is_null),
       CONVERT(decimal(7,2), 100.0 * SUM(n.is_null) / NULLIF(COUNT_BIG(*), 0))
FROM raw.employees AS t
CROSS APPLY (VALUES
    (N'employee_id', CONVERT(bigint, CASE WHEN t.employee_id IS NULL THEN 1 ELSE 0 END)),
    (N'first_name', CONVERT(bigint, CASE WHEN t.first_name IS NULL THEN 1 ELSE 0 END)),
    (N'middle_initial', CONVERT(bigint, CASE WHEN t.middle_initial IS NULL THEN 1 ELSE 0 END)),
    (N'last_name', CONVERT(bigint, CASE WHEN t.last_name IS NULL THEN 1 ELSE 0 END)),
    (N'birth_date', CONVERT(bigint, CASE WHEN t.birth_date IS NULL THEN 1 ELSE 0 END)),
    (N'gender', CONVERT(bigint, CASE WHEN t.gender IS NULL THEN 1 ELSE 0 END)),
    (N'city_id', CONVERT(bigint, CASE WHEN t.city_id IS NULL THEN 1 ELSE 0 END)),
    (N'hire_date', CONVERT(bigint, CASE WHEN t.hire_date IS NULL THEN 1 ELSE 0 END))
) AS n(column_name, is_null)
GROUP BY n.column_name

UNION ALL

SELECT N'products', n.column_name, COUNT_BIG(*), SUM(n.is_null),
       CONVERT(decimal(7,2), 100.0 * SUM(n.is_null) / NULLIF(COUNT_BIG(*), 0))
FROM raw.products AS t
CROSS APPLY (VALUES
    (N'product_id', CONVERT(bigint, CASE WHEN t.product_id IS NULL THEN 1 ELSE 0 END)),
    (N'product_name', CONVERT(bigint, CASE WHEN t.product_name IS NULL THEN 1 ELSE 0 END)),
    (N'price', CONVERT(bigint, CASE WHEN t.price IS NULL THEN 1 ELSE 0 END)),
    (N'category_id', CONVERT(bigint, CASE WHEN t.category_id IS NULL THEN 1 ELSE 0 END)),
    (N'product_class', CONVERT(bigint, CASE WHEN t.product_class IS NULL THEN 1 ELSE 0 END)),
    (N'modify_date', CONVERT(bigint, CASE WHEN t.modify_date IS NULL THEN 1 ELSE 0 END)),
    (N'resistant', CONVERT(bigint, CASE WHEN t.resistant IS NULL THEN 1 ELSE 0 END)),
    (N'is_allergic', CONVERT(bigint, CASE WHEN t.is_allergic IS NULL THEN 1 ELSE 0 END)),
    (N'vitality_days', CONVERT(bigint, CASE WHEN t.vitality_days IS NULL THEN 1 ELSE 0 END))
) AS n(column_name, is_null)
GROUP BY n.column_name
ORDER BY table_name, column_name;

PRINT N'C. Orphan and null foreign-key counts';
SELECT relation_name, checked_rows, null_key_rows, orphan_rows
FROM (
    SELECT N'sales.product_id -> products.product_id' AS relation_name, COUNT_BIG(*) AS checked_rows,
           SUM(CONVERT(bigint, CASE WHEN s.product_id IS NULL THEN 1 ELSE 0 END)) AS null_key_rows,
           SUM(CONVERT(bigint, CASE WHEN s.product_id IS NOT NULL AND p.product_id IS NULL THEN 1 ELSE 0 END)) AS orphan_rows
    FROM raw.sales AS s LEFT JOIN raw.products AS p ON p.product_id = s.product_id
    UNION ALL
    SELECT N'sales.customer_id -> customers.customer_id', COUNT_BIG(*),
           SUM(CONVERT(bigint, CASE WHEN s.customer_id IS NULL THEN 1 ELSE 0 END)),
           SUM(CONVERT(bigint, CASE WHEN s.customer_id IS NOT NULL AND c.customer_id IS NULL THEN 1 ELSE 0 END))
    FROM raw.sales AS s LEFT JOIN raw.customers AS c ON c.customer_id = s.customer_id
    UNION ALL
    SELECT N'sales.salesperson_id -> employees.employee_id', COUNT_BIG(*),
           SUM(CONVERT(bigint, CASE WHEN s.salesperson_id IS NULL THEN 1 ELSE 0 END)),
           SUM(CONVERT(bigint, CASE WHEN s.salesperson_id IS NOT NULL AND e.employee_id IS NULL THEN 1 ELSE 0 END))
    FROM raw.sales AS s LEFT JOIN raw.employees AS e ON e.employee_id = s.salesperson_id
    UNION ALL
    SELECT N'products.category_id -> categories.category_id', COUNT_BIG(*),
           SUM(CONVERT(bigint, CASE WHEN p.category_id IS NULL THEN 1 ELSE 0 END)),
           SUM(CONVERT(bigint, CASE WHEN p.category_id IS NOT NULL AND c.category_id IS NULL THEN 1 ELSE 0 END))
    FROM raw.products AS p LEFT JOIN raw.categories AS c ON c.category_id = p.category_id
    UNION ALL
    SELECT N'customers.city_id -> cities.city_id', COUNT_BIG(*),
           SUM(CONVERT(bigint, CASE WHEN c.city_id IS NULL THEN 1 ELSE 0 END)),
           SUM(CONVERT(bigint, CASE WHEN c.city_id IS NOT NULL AND city.city_id IS NULL THEN 1 ELSE 0 END))
    FROM raw.customers AS c LEFT JOIN raw.cities AS city ON city.city_id = c.city_id
    UNION ALL
    SELECT N'cities.country_id -> countries.country_id', COUNT_BIG(*),
           SUM(CONVERT(bigint, CASE WHEN city.country_id IS NULL THEN 1 ELSE 0 END)),
           SUM(CONVERT(bigint, CASE WHEN city.country_id IS NOT NULL AND country.country_id IS NULL THEN 1 ELSE 0 END))
    FROM raw.cities AS city LEFT JOIN raw.countries AS country ON country.country_id = city.country_id
) AS relationships
ORDER BY relation_name;

PRINT N'C. Dimension rows with no path to a sales line';
SELECT dimension_name, COUNT_BIG(*) AS dimension_rows,
       SUM(CONVERT(bigint, used_flag)) AS used_rows,
       COUNT_BIG(*) - SUM(CONVERT(bigint, used_flag)) AS unused_rows
FROM (
    SELECT N'products' AS dimension_name, p.product_id AS dimension_key,
           CASE WHEN EXISTS (SELECT 1 FROM raw.sales s WHERE s.product_id = p.product_id) THEN 1 ELSE 0 END AS used_flag
    FROM raw.products p
    UNION ALL
    SELECT N'categories', c.category_id,
           CASE WHEN EXISTS (
               SELECT 1 FROM raw.products p JOIN raw.sales s ON s.product_id = p.product_id
               WHERE p.category_id = c.category_id
           ) THEN 1 ELSE 0 END
    FROM raw.categories c
    UNION ALL
    SELECT N'customers', c.customer_id,
           CASE WHEN EXISTS (SELECT 1 FROM raw.sales s WHERE s.customer_id = c.customer_id) THEN 1 ELSE 0 END
    FROM raw.customers c
    UNION ALL
    SELECT N'employees', e.employee_id,
           CASE WHEN EXISTS (SELECT 1 FROM raw.sales s WHERE s.salesperson_id = e.employee_id) THEN 1 ELSE 0 END
    FROM raw.employees e
    UNION ALL
    SELECT N'cities', city.city_id,
           CASE WHEN EXISTS (
               SELECT 1 FROM raw.customers c JOIN raw.sales s ON s.customer_id = c.customer_id
               WHERE c.city_id = city.city_id
           ) THEN 1 ELSE 0 END
    FROM raw.cities city
    UNION ALL
    SELECT N'countries', country.country_id,
           CASE WHEN EXISTS (
               SELECT 1 FROM raw.cities city JOIN raw.customers c ON c.city_id = city.city_id
               JOIN raw.sales s ON s.customer_id = c.customer_id
               WHERE city.country_id = country.country_id
           ) THEN 1 ELSE 0 END
    FROM raw.countries country
) AS usage_profile
GROUP BY dimension_name
ORDER BY dimension_name;
