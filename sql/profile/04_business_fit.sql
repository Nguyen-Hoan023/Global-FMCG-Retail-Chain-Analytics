USE [fmcg];
SET NOCOUNT ON;

PRINT N'Business fit: quantity and sales lines by discount level';
SELECT discount,
       COUNT_BIG(*) AS sales_lines,
       SUM(CONVERT(bigint, quantity)) AS reported_units,
       AVG(CONVERT(decimal(20,4), quantity)) AS avg_units_per_line,
       SUM(CONVERT(bigint, CASE WHEN quantity <= 0 THEN 1 ELSE 0 END)) AS nonpositive_quantity_lines
FROM raw.sales
GROUP BY discount
ORDER BY discount;

PRINT N'Business fit: quantity by discount within product category';
SELECT category.category_name, s.discount,
       COUNT_BIG(*) AS sales_lines,
       SUM(CONVERT(bigint, s.quantity)) AS reported_units,
       AVG(CONVERT(decimal(20,4), s.quantity)) AS avg_units_per_line,
       SUM(CONVERT(bigint, CASE WHEN s.quantity <= 0 THEN 1 ELSE 0 END)) AS nonpositive_quantity_lines
FROM raw.sales AS s
JOIN raw.products AS product ON product.product_id = s.product_id
JOIN raw.categories AS category ON category.category_id = product.category_id
GROUP BY category.category_name, s.discount
ORDER BY category.category_name, s.discount;

PRINT N'Business fit: concentration across hours, weekdays, categories and countries';
WITH hourly AS (
    SELECT DATEPART(hour, sales_date) AS bucket, COUNT_BIG(*) AS n
    FROM raw.sales WHERE sales_date IS NOT NULL GROUP BY DATEPART(hour, sales_date)
), weekday AS (
    SELECT DATEDIFF(day, CONVERT(date, '19000101', 112), CONVERT(date, sales_date)) % 7 AS bucket,
           COUNT_BIG(*) AS n
    FROM raw.sales WHERE sales_date IS NOT NULL
    GROUP BY DATEDIFF(day, CONVERT(date, '19000101', 112), CONVERT(date, sales_date)) % 7
), category AS (
    SELECT c.category_id AS bucket, COUNT_BIG(*) AS n
    FROM raw.sales s JOIN raw.products p ON p.product_id = s.product_id
    JOIN raw.categories c ON c.category_id = p.category_id
    GROUP BY c.category_id
), country AS (
    SELECT c.country_id AS bucket, COUNT_BIG(*) AS n
    FROM raw.sales s JOIN raw.customers cu ON cu.customer_id = s.customer_id
    JOIN raw.cities ci ON ci.city_id = cu.city_id
    JOIN raw.countries c ON c.country_id = ci.country_id
    GROUP BY c.country_id
)
SELECT N'hour' AS dimension_name, COUNT_BIG(*) AS observed_buckets,
       MIN(n) AS min_lines, MAX(n) AS max_lines, AVG(CONVERT(float, n)) AS avg_lines,
       STDEV(CONVERT(float, n)) / NULLIF(AVG(CONVERT(float, n)), 0) AS coefficient_of_variation,
       SUM(n) AS total_lines
FROM hourly
UNION ALL
SELECT N'weekday', COUNT_BIG(*), MIN(n), MAX(n), AVG(CONVERT(float, n)),
       STDEV(CONVERT(float, n)) / NULLIF(AVG(CONVERT(float, n)), 0), SUM(n)
FROM weekday
UNION ALL
SELECT N'category', COUNT_BIG(*), MIN(n), MAX(n), AVG(CONVERT(float, n)),
       STDEV(CONVERT(float, n)) / NULLIF(AVG(CONVERT(float, n)), 0), SUM(n)
FROM category
UNION ALL
SELECT N'country', COUNT_BIG(*), MIN(n), MAX(n), AVG(CONVERT(float, n)),
       STDEV(CONVERT(float, n)) / NULLIF(AVG(CONVERT(float, n)), 0), SUM(n)
FROM country
ORDER BY dimension_name;

PRINT N'Business fit: row counts and reported amount concentration by product category';
SELECT c.category_name,
       COUNT_BIG(*) AS sales_lines,
       SUM(CONVERT(bigint, s.quantity)) AS reported_units,
       SUM(s.total_price) AS source_total_price_sum,
       CONVERT(decimal(9,4), 100.0 * COUNT_BIG(*) / SUM(COUNT_BIG(*)) OVER ()) AS line_share_pct
FROM raw.sales AS s
JOIN raw.products AS p ON p.product_id = s.product_id
JOIN raw.categories AS c ON c.category_id = p.category_id
GROUP BY c.category_name
ORDER BY sales_lines DESC;

PRINT N'Business fit: row counts and reported amount concentration by customer country';
SELECT country.country_name,
       COUNT_BIG(*) AS sales_lines,
       SUM(CONVERT(bigint, s.quantity)) AS reported_units,
       SUM(s.total_price) AS source_total_price_sum,
       CONVERT(decimal(9,4), 100.0 * COUNT_BIG(*) / SUM(COUNT_BIG(*)) OVER ()) AS line_share_pct
FROM raw.sales AS s
JOIN raw.customers AS customer ON customer.customer_id = s.customer_id
JOIN raw.cities AS city ON city.city_id = customer.city_id
JOIN raw.countries AS country ON country.country_id = city.country_id
GROUP BY country.country_name
ORDER BY sales_lines DESC;
