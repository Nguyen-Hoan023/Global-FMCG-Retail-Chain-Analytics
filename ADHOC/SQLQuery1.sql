--q1
SELECT
    COUNT_BIG(*) AS sales_lines,
    SUM(quantity) AS units_sold,
    SUM(gross_amount) AS gross_before_discount,
    SUM(discount_amount) AS discount_amount,
    SUM(net_revenue) AS net_revenue
FROM mart.fact_sales;


--q2
SELECT
    category_name,
    COUNT(*) AS catalog_sku_count,
    CAST(AVG(price_raw) AS DECIMAL(12, 2)) AS avg_catalog_price,
    CAST(MIN(price_raw) AS DECIMAL(12, 2)) AS min_catalog_price,
    CAST(MAX(price_raw) AS DECIMAL(12, 2)) AS max_catalog_price
FROM mart.dim_product
WHERE product_id IS NOT NULL  -- bỏ dòng Unknown
GROUP BY category_name
ORDER BY category_name;


--q3
SELECT TOP (10)
    city_name,
    country_name,
    COUNT_BIG(*) AS customers
FROM mart.dim_customer
WHERE customer_id IS NOT NULL       -- bỏ dòng Unknown customer
  AND city_name <> N'Unknown'
  AND country_name <> N'Unknown'
GROUP BY city_name, country_name
ORDER BY customers DESC, city_name, country_name;


--q5+11
WITH monthly AS (
    SELECT d.year_month,
           MAX(CAST(d.is_partial_month AS INT)) AS is_partial,
           COUNT(DISTINCT d.date_key)           AS days_with_data,
           SUM(f.quantity)                      AS qty
    FROM mart.fact_sales f
    JOIN mart.dim_date  d ON d.date_key = f.date_key
    WHERE f.date_key <> -1                      -- loại dòng thiếu ngày TRƯỚC khi gom nhóm
    GROUP BY d.year_month
)
SELECT year_month, qty,
       CAST(qty AS DECIMAL(18,2)) / days_with_data AS avg_qty_per_day,
       SUM(qty) OVER (ORDER BY year_month ROWS UNBOUNDED PRECEDING) AS cumulative_qty,
       is_partial
FROM monthly
ORDER BY year_month;
--2
SELECT SUM(CASE WHEN date_key = -1 THEN quantity END) AS qty_unknown_date,
       SUM(CASE WHEN date_key <> -1 THEN quantity END) AS qty_dated,
       SUM(quantity)                                   AS qty_total
FROM mart.fact_sales;


--q6
WITH product_sales AS (
    SELECT p.category_name,
           p.product_id,
           p.product_name,
           SUM(f.quantity) AS units_sold
    FROM mart.fact_sales  f
    JOIN mart.dim_product p ON p.product_key = f.product_key
    WHERE f.product_key <> -1                 -- dòng không xác định được sản phẩm: báo cáo riêng
    GROUP BY p.category_name, p.product_id, p.product_name
),
ranked AS (
    SELECT category_name, product_name, units_sold,
           ROW_NUMBER() OVER (
               PARTITION BY category_name
               ORDER BY units_sold DESC, product_id   -- product_id là duy nhất nên thứ tự luôn xác định
           ) AS rank_in_category
    FROM product_sales
)
SELECT category_name, product_name, units_sold, rank_in_category
FROM ranked
WHERE rank_in_category <= 5
ORDER BY category_name, rank_in_category;


--q10:
WITH sold AS (
    SELECT product_key,
           COUNT_BIG(*) AS sales_lines,
           SUM(quantity) AS units,
           MAX(CASE WHEN date_key <> -1 THEN date_key END) AS last_date_key
    FROM mart.fact_sales
    GROUP BY product_key
)
SELECT TOP (10)
       p.product_id, p.product_name, p.category_name, p.price_raw,
       ISNULL(s.sales_lines, 0) AS sales_lines,
       ISNULL(s.units, 0)       AS units,
       d.full_date              AS last_sale_date,
       CASE WHEN s.product_key IS NULL THEN N'Chưa từng bán' ELSE N'Có bán, chậm nhất' END AS status,
       SUM(CASE WHEN s.product_key IS NULL THEN 1 ELSE 0 END) OVER () AS zombie_count_total
FROM mart.dim_product p
LEFT JOIN sold s          ON s.product_key = p.product_key
LEFT JOIN mart.dim_date d ON d.date_key    = s.last_date_key
WHERE p.product_key <> -1
ORDER BY ISNULL(s.units, 0), p.product_id;


--q12
WITH customer_spend AS (
    SELECT s.customer_id,
           SUM(s.quantity * p.price_raw * (1 - s.discount_raw)) AS total_spend
    FROM staging.sales s
    JOIN staging.products p ON p.product_id = s.product_id
    WHERE s.customer_id IS NOT NULL
    GROUP BY s.customer_id
),
ranked AS (
    SELECT customer_id, total_spend,
           NTILE(4) OVER (ORDER BY total_spend DESC, customer_id) AS spend_group   -- 1 = chi cao nhất
    FROM customer_spend
)
SELECT
    spend_group,
    CASE spend_group WHEN 1 THEN N'Top 25%'
                     WHEN 2 THEN N'Trên trung bình'
                     WHEN 3 THEN N'Dưới trung bình'
                     ELSE N'Thấp nhất' END                                       AS segment,
    COUNT(*)                                                                    AS customers,
    CAST(MIN(total_spend) AS DECIMAL(18,2))                                     AS min_spend,
    CAST(MAX(total_spend) AS DECIMAL(18,2))                                     AS max_spend,
    CAST(SUM(total_spend) AS DECIMAL(18,2))                                     AS total_spend,
    CAST(AVG(total_spend) AS DECIMAL(18,2))                                     AS avg_spend,
    CAST(100.0 * SUM(total_spend) / SUM(SUM(total_spend)) OVER () AS DECIMAL(5,2)) AS pct_of_total_spend
FROM ranked
GROUP BY spend_group
ORDER BY spend_group;

--Q13
WITH monthly_category AS (
    SELECT DATEFROMPARTS(YEAR(s.sales_day), MONTH(s.sales_day), 1) AS month_start,   -- NULL nếu thiếu ngày
           COALESCE(c.category_name, N'Unknown')                    AS category_name,
           SUM(s.quantity * p.price_raw * (1 - s.discount_raw))     AS net_revenue
    FROM staging.sales s
    JOIN staging.products p        ON p.product_id  = s.product_id
    LEFT JOIN staging.categories c ON c.category_id = p.category_id
    GROUP BY DATEFROMPARTS(YEAR(s.sales_day), MONTH(s.sales_day), 1),
             COALESCE(c.category_name, N'Unknown')
)
SELECT COALESCE(LEFT(CONVERT(CHAR(10), month_start, 23), 7), N'NULL') AS year_month,
       category_name,
       CAST(net_revenue AS DECIMAL(18,2))                           AS net_revenue,
       CAST(100.0 * net_revenue / SUM(net_revenue) OVER (PARTITION BY month_start)
            AS DECIMAL(5,2))                                        AS pct_of_month
FROM monthly_category
ORDER BY CASE WHEN month_start IS NULL THEN 1 ELSE 0 END,   -- "Không rõ ngày" xuống cuối bảng
         month_start, pct_of_month DESC, category_name;