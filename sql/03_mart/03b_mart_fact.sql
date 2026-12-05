/* P3 / 03b: one fact row per staging.sales.sales_id. Run after 03a.
   Revenue formula follows the project brief. Set @include_revenue=0 to leave
   amount columns NULL while revenue assumptions remain pending. */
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

IF OBJECT_ID(N'staging.sales', N'U') IS NULL OR OBJECT_ID(N'staging.products', N'U') IS NULL
   OR OBJECT_ID(N'mart.dim_date', N'U') IS NULL OR OBJECT_ID(N'mart.dim_product', N'U') IS NULL
   OR OBJECT_ID(N'mart.dim_customer', N'U') IS NULL OR OBJECT_ID(N'mart.dim_employee', N'U') IS NULL
    THROW 53100, 'Required staging or mart dimensions are missing. Run P2 and 03a first.', 1;

DROP TABLE IF EXISTS mart.fact_sales;
CREATE TABLE mart.fact_sales (
    sales_id int NOT NULL, date_key int NOT NULL, product_key int NOT NULL,
    customer_key int NOT NULL, employee_key int NOT NULL, quantity int NULL,
    unit_price_used decimal(12,4) NULL, discount_raw decimal(10,2) NULL,
    is_date_missing bit NOT NULL, is_quantity_valid bit NOT NULL,
    is_discount_in_0_1 bit NOT NULL, is_revenue_calculable bit NOT NULL,
    product_key_status varchar(8) NOT NULL, customer_key_status varchar(8) NOT NULL,
    employee_key_status varchar(8) NOT NULL,
    gross_amount decimal(20,6) NULL, discount_amount decimal(20,6) NULL,
    net_revenue decimal(20,6) NULL
);

DECLARE @include_revenue bit = 1; -- công thức theo brief đã được chốt
INSERT INTO mart.fact_sales WITH (TABLOCK)
    (sales_id, date_key, product_key, customer_key, employee_key, quantity, unit_price_used, discount_raw,
     is_date_missing, is_quantity_valid, is_discount_in_0_1, is_revenue_calculable,
     product_key_status, customer_key_status, employee_key_status, gross_amount, discount_amount, net_revenue)
SELECT s.sales_id,
    CASE WHEN s.sales_day IS NULL THEN -1 ELSE YEAR(s.sales_day)*10000 + MONTH(s.sales_day)*100 + DAY(s.sales_day) END,
    COALESCE(dp.product_key, -1), COALESCE(dc.customer_key, -1), COALESCE(de.employee_key, -1),
    s.quantity, p.price_raw, s.discount_raw,
    CONVERT(bit, CASE WHEN s.sales_date IS NULL THEN 1 ELSE 0 END),
    s.is_quantity_valid, s.is_discount_in_0_1,
    CONVERT(bit, CASE WHEN s.is_quantity_valid=1 AND s.is_discount_in_0_1=1
                           AND s.discount_raw IS NOT NULL AND p.price_raw>0 THEN 1 ELSE 0 END),
    s.product_key_status, s.customer_key_status, s.employee_key_status,
    CASE WHEN @include_revenue=1 AND s.is_quantity_valid=1 AND s.is_discount_in_0_1=1
              AND s.discount_raw IS NOT NULL AND p.price_raw>0
         THEN CONVERT(decimal(20,6), CONVERT(decimal(12,0),s.quantity)*p.price_raw) END,
    CASE WHEN @include_revenue=1 AND s.is_quantity_valid=1 AND s.is_discount_in_0_1=1
              AND s.discount_raw IS NOT NULL AND p.price_raw>0
         THEN CONVERT(decimal(20,6), CONVERT(decimal(12,0),s.quantity)*p.price_raw*s.discount_raw) END,
    CASE WHEN @include_revenue=1 AND s.is_quantity_valid=1 AND s.is_discount_in_0_1=1
              AND s.discount_raw IS NOT NULL AND p.price_raw>0
         THEN CONVERT(decimal(20,6), CONVERT(decimal(12,0),s.quantity)*p.price_raw*(1-s.discount_raw)) END
FROM staging.sales s
LEFT JOIN mart.dim_product dp ON dp.product_id=s.product_id
LEFT JOIN mart.dim_customer dc ON dc.customer_id=s.customer_id
LEFT JOIN mart.dim_employee de ON de.employee_id=s.employee_id
LEFT JOIN staging.products p ON p.product_id=s.product_id;

CREATE CLUSTERED COLUMNSTORE INDEX CCI_mart_fact_sales ON mart.fact_sales;
ALTER TABLE mart.fact_sales ADD CONSTRAINT PK_mart_fact_sales PRIMARY KEY NONCLUSTERED (sales_id);

SELECT COUNT_BIG(*) AS fact_rows, SUM(CONVERT(decimal(38,0),quantity)) AS units_sold,
       COUNT_BIG(net_revenue) AS rows_with_net_revenue,
       COUNT_BIG(*)-COUNT_BIG(net_revenue) AS rows_without_net_revenue
FROM mart.fact_sales;
GO
