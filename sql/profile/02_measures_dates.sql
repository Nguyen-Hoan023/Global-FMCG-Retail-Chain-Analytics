USE [fmcg];
SET NOCOUNT ON;

PRINT N'D. Sales measures and product price';
SELECT
    COUNT_BIG(*) AS sales_rows,
    COUNT_BIG(total_price) AS total_price_nonnull_rows,
    SUM(CONVERT(bigint, CASE WHEN total_price = 0 THEN 1 ELSE 0 END)) AS total_price_zero_rows,
    SUM(CONVERT(bigint, CASE WHEN total_price <> 0 THEN 1 ELSE 0 END)) AS total_price_nonzero_rows,
    MIN(total_price) AS total_price_min,
    MAX(total_price) AS total_price_max,
    SUM(total_price) AS total_price_sum
FROM raw.sales;

SELECT
    COUNT_BIG(*) AS sales_rows,
    SUM(CONVERT(bigint, CASE WHEN quantity IS NULL THEN 1 ELSE 0 END)) AS quantity_null_rows,
    SUM(CONVERT(bigint, CASE WHEN quantity <= 0 THEN 1 ELSE 0 END)) AS quantity_nonpositive_rows,
    MIN(quantity) AS quantity_min,
    MAX(quantity) AS quantity_max,
    AVG(CONVERT(decimal(20,4), quantity)) AS quantity_avg
FROM raw.sales;

SELECT
    COUNT_BIG(*) AS product_rows,
    SUM(CONVERT(bigint, CASE WHEN price IS NULL THEN 1 ELSE 0 END)) AS price_null_rows,
    SUM(CONVERT(bigint, CASE WHEN price = 0 THEN 1 ELSE 0 END)) AS price_zero_rows,
    SUM(CONVERT(bigint, CASE WHEN price < 0 THEN 1 ELSE 0 END)) AS price_negative_rows,
    MIN(price) AS price_min,
    MAX(price) AS price_max,
    AVG(price) AS price_avg
FROM raw.products;

SELECT
    COUNT_BIG(*) AS sales_rows,
    SUM(CONVERT(bigint, CASE WHEN discount IS NULL THEN 1 ELSE 0 END)) AS discount_null_rows,
    MIN(discount) AS discount_min,
    MAX(discount) AS discount_max,
    COUNT_BIG(DISTINCT discount) AS distinct_discount_levels
FROM raw.sales;

SELECT discount, COUNT_BIG(*) AS sales_lines,
       AVG(CONVERT(decimal(20,4), quantity)) AS avg_quantity,
       MIN(quantity) AS min_quantity, MAX(quantity) AS max_quantity
FROM raw.sales
GROUP BY discount
ORDER BY discount;

PRINT N'D. Candidate gross/net amounts; descriptive only until discount semantics are confirmed';
SELECT
    COUNT_BIG(*) AS sales_rows,
    SUM(CONVERT(bigint, CASE WHEN s.product_id IS NOT NULL AND p.product_id IS NULL THEN 1 ELSE 0 END)) AS product_orphan_rows,
    SUM(CONVERT(bigint, CASE WHEN s.quantity IS NULL OR p.price IS NULL THEN 1 ELSE 0 END)) AS rows_missing_quantity_or_price,
    SUM(CONVERT(decimal(38,6), CONVERT(decimal(20,0), s.quantity) * p.price)) AS candidate_gross_amount,
    SUM(CONVERT(decimal(38,6), CONVERT(decimal(20,0), s.quantity) * p.price * (1 - CONVERT(decimal(12,6), s.discount)))) AS candidate_net_if_discount_0_to_1,
    SUM(CONVERT(decimal(38,6), CONVERT(decimal(20,0), s.quantity) * p.price * (1 - CONVERT(decimal(12,6), s.discount) / 100))) AS candidate_net_if_discount_0_to_100
FROM raw.sales AS s
LEFT JOIN raw.products AS p ON p.product_id = s.product_id;

PRINT N'E. Sales date range and requested analysis window';
SELECT
    MIN(sales_date) AS min_sales_datetime,
    MAX(sales_date) AS max_sales_datetime,
    SUM(CONVERT(bigint, CASE WHEN sales_date IS NULL THEN 1 ELSE 0 END)) AS null_sales_date_rows,
    SUM(CONVERT(bigint, CASE WHEN sales_date < '20180101' OR sales_date >= '20180510' THEN 1 ELSE 0 END)) AS rows_outside_2018_01_01_to_2018_05_09
FROM raw.sales;

SELECT DATEFROMPARTS(YEAR(sales_date), MONTH(sales_date), 1) AS sales_month,
       COUNT_BIG(*) AS sales_lines,
       COUNT_BIG(DISTINCT CONVERT(date, sales_date)) AS observed_days,
       MIN(CONVERT(date, sales_date)) AS first_observed_day,
       MAX(CONVERT(date, sales_date)) AS last_observed_day
FROM raw.sales
WHERE sales_date IS NOT NULL
GROUP BY DATEFROMPARTS(YEAR(sales_date), MONTH(sales_date), 1)
ORDER BY sales_month;

SELECT CONVERT(date, sales_date) AS sales_day, COUNT_BIG(*) AS sales_lines
FROM raw.sales
WHERE sales_date IS NOT NULL
GROUP BY CONVERT(date, sales_date)
ORDER BY sales_day;

SELECT
    CASE (DATEDIFF(day, CONVERT(date, '19000101', 112), CONVERT(date, sales_date)) % 7)
        WHEN 0 THEN N'Monday' WHEN 1 THEN N'Tuesday' WHEN 2 THEN N'Wednesday'
        WHEN 3 THEN N'Thursday' WHEN 4 THEN N'Friday' WHEN 5 THEN N'Saturday'
        WHEN 6 THEN N'Sunday'
    END AS weekday_name,
    COUNT_BIG(*) AS sales_lines
FROM raw.sales
WHERE sales_date IS NOT NULL
GROUP BY DATEDIFF(day, CONVERT(date, '19000101', 112), CONVERT(date, sales_date)) % 7
ORDER BY DATEDIFF(day, CONVERT(date, '19000101', 112), CONVERT(date, sales_date)) % 7;

SELECT DATEPART(hour, sales_date) AS sales_hour, COUNT_BIG(*) AS sales_lines
FROM raw.sales
WHERE sales_date IS NOT NULL
GROUP BY DATEPART(hour, sales_date)
ORDER BY sales_hour;

DECLARE @min_day date = (SELECT MIN(CONVERT(date, sales_date)) FROM raw.sales WHERE sales_date IS NOT NULL);
DECLARE @max_day date = (SELECT MAX(CONVERT(date, sales_date)) FROM raw.sales WHERE sales_date IS NOT NULL);
;WITH calendar_days AS (
    SELECT @min_day AS sales_day
    WHERE @min_day IS NOT NULL
    UNION ALL
    SELECT DATEADD(day, 1, sales_day)
    FROM calendar_days
    WHERE sales_day < @max_day
)
SELECT d.sales_day AS missing_sales_day
FROM calendar_days AS d
WHERE NOT EXISTS (
    SELECT 1 FROM raw.sales AS s
    WHERE s.sales_date >= d.sales_day AND s.sales_date < DATEADD(day, 1, d.sales_day)
)
ORDER BY d.sales_day
OPTION (MAXRECURSION 0);

SELECT
    COUNT_BIG(*) AS may_sales_lines,
    COUNT_BIG(DISTINCT CONVERT(date, sales_date)) AS may_observed_days,
    MIN(CONVERT(date, sales_date)) AS may_first_day,
    MAX(CONVERT(date, sales_date)) AS may_last_day
FROM raw.sales
WHERE sales_date >= '20180501' AND sales_date < '20180601';
