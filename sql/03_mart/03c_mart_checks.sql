/* P3 / 03c: read-only reconciliation. Run after 03a and 03b; all rows must PASS. */
USE [fmcg];
SET NOCOUNT ON;
IF OBJECT_ID(N'mart.fact_sales', N'U') IS NULL OR OBJECT_ID(N'mart.dim_date', N'U') IS NULL
   OR OBJECT_ID(N'mart.dim_product', N'U') IS NULL OR OBJECT_ID(N'mart.dim_customer', N'U') IS NULL
   OR OBJECT_ID(N'mart.dim_employee', N'U') IS NULL
    THROW 53200, 'Mart tables are missing. Run 03a and 03b first.', 1;

DECLARE @checks TABLE (check_name nvarchar(120) NOT NULL, expected decimal(38,4) NOT NULL, actual decimal(38,4) NOT NULL);
INSERT INTO @checks (check_name, expected, actual)
SELECT N'Fact rows = staging.sales rows', CONVERT(decimal(38,4),(SELECT COUNT_BIG(*) FROM staging.sales)), CONVERT(decimal(38,4),(SELECT COUNT_BIG(*) FROM mart.fact_sales))
UNION ALL SELECT N'SUM(quantity) fact = staging', COALESCE((SELECT SUM(CONVERT(decimal(38,4),quantity)) FROM staging.sales),0), COALESCE((SELECT SUM(CONVERT(decimal(38,4),quantity)) FROM mart.fact_sales),0)
UNION ALL SELECT N'sales_id unique in fact', CONVERT(decimal(38,4),(SELECT COUNT_BIG(*) FROM mart.fact_sales)), CONVERT(decimal(38,4),(SELECT COUNT_BIG(DISTINCT sales_id) FROM mart.fact_sales))
UNION ALL SELECT N'dim_product rows = staging + Unknown', CONVERT(decimal(38,4),(SELECT COUNT_BIG(*)+1 FROM staging.products)), CONVERT(decimal(38,4),(SELECT COUNT_BIG(*) FROM mart.dim_product))
UNION ALL SELECT N'dim_customer rows = staging + Unknown', CONVERT(decimal(38,4),(SELECT COUNT_BIG(*)+1 FROM staging.customers)), CONVERT(decimal(38,4),(SELECT COUNT_BIG(*) FROM mart.dim_customer))
UNION ALL SELECT N'dim_employee rows = staging + Unknown', CONVERT(decimal(38,4),(SELECT COUNT_BIG(*)+1 FROM staging.employees)), CONVERT(decimal(38,4),(SELECT COUNT_BIG(*) FROM mart.dim_employee))
UNION ALL SELECT N'dim_date covers every day + Unknown', CONVERT(decimal(38,4),(SELECT DATEDIFF(DAY,MIN(sales_day),MAX(sales_day))+2 FROM staging.sales WHERE sales_day IS NOT NULL)), CONVERT(decimal(38,4),(SELECT COUNT_BIG(*) FROM mart.dim_date))
UNION ALL SELECT N'Unknown date rows = missing sales_day', CONVERT(decimal(38,4),(SELECT COUNT_BIG(*) FROM staging.sales WHERE sales_day IS NULL)), CONVERT(decimal(38,4),(SELECT COUNT_BIG(*) FROM mart.fact_sales WHERE date_key=-1))
UNION ALL SELECT N'Unknown product rows = non-ok staging keys', CONVERT(decimal(38,4),(SELECT COUNT_BIG(*) FROM staging.sales WHERE product_key_status<>'ok')), CONVERT(decimal(38,4),(SELECT COUNT_BIG(*) FROM mart.fact_sales WHERE product_key=-1))
UNION ALL SELECT N'Unknown customer rows = non-ok staging keys', CONVERT(decimal(38,4),(SELECT COUNT_BIG(*) FROM staging.sales WHERE customer_key_status<>'ok')), CONVERT(decimal(38,4),(SELECT COUNT_BIG(*) FROM mart.fact_sales WHERE customer_key=-1))
UNION ALL SELECT N'Unknown employee rows = non-ok staging keys', CONVERT(decimal(38,4),(SELECT COUNT_BIG(*) FROM staging.sales WHERE employee_key_status<>'ok')), CONVERT(decimal(38,4),(SELECT COUNT_BIG(*) FROM mart.fact_sales WHERE employee_key=-1))
UNION ALL SELECT N'No fact date keys missing from dim_date', 0, CONVERT(decimal(38,4),(SELECT COUNT_BIG(*) FROM mart.fact_sales f WHERE NOT EXISTS (SELECT 1 FROM mart.dim_date d WHERE d.date_key=f.date_key)))
UNION ALL SELECT N'No fact product keys missing from dim_product', 0, CONVERT(decimal(38,4),(SELECT COUNT_BIG(*) FROM mart.fact_sales f WHERE NOT EXISTS (SELECT 1 FROM mart.dim_product d WHERE d.product_key=f.product_key)))
UNION ALL SELECT N'No fact customer keys missing from dim_customer', 0, CONVERT(decimal(38,4),(SELECT COUNT_BIG(*) FROM mart.fact_sales f WHERE NOT EXISTS (SELECT 1 FROM mart.dim_customer d WHERE d.customer_key=f.customer_key)))
UNION ALL SELECT N'No fact employee keys missing from dim_employee', 0, CONVERT(decimal(38,4),(SELECT COUNT_BIG(*) FROM mart.fact_sales f WHERE NOT EXISTS (SELECT 1 FROM mart.dim_employee d WHERE d.employee_key=f.employee_key)))
UNION ALL SELECT N'dim_date minimum = staging minimum', CONVERT(decimal(38,4),(SELECT CONVERT(char(8),MIN(sales_day),112) FROM staging.sales WHERE sales_day IS NOT NULL)), CONVERT(decimal(38,4),(SELECT CONVERT(char(8),MIN(full_date),112) FROM mart.dim_date WHERE full_date IS NOT NULL))
UNION ALL SELECT N'dim_date maximum = staging maximum', CONVERT(decimal(38,4),(SELECT CONVERT(char(8),MAX(sales_day),112) FROM staging.sales WHERE sales_day IS NOT NULL)), CONVERT(decimal(38,4),(SELECT CONVERT(char(8),MAX(full_date),112) FROM mart.dim_date WHERE full_date IS NOT NULL))
UNION ALL SELECT N'Revenue columns are all pending or fully populated',
    CONVERT(decimal(38,4), CASE WHEN (SELECT COUNT_BIG(*) FROM mart.fact_sales WHERE gross_amount IS NOT NULL OR discount_amount IS NOT NULL OR net_revenue IS NOT NULL)=0 THEN 0
         ELSE (SELECT COUNT_BIG(*) FROM staging.sales s JOIN staging.products p ON p.product_id=s.product_id
               WHERE s.is_quantity_valid=1 AND s.is_discount_in_0_1=1 AND s.discount_raw IS NOT NULL AND p.price_raw>0) END),
    CONVERT(decimal(38,4),(SELECT COUNT_BIG(*) FROM mart.fact_sales WHERE gross_amount IS NOT NULL AND discount_amount IS NOT NULL AND net_revenue IS NOT NULL))
UNION ALL SELECT N'Revenue formula mismatches = 0', 0,
    CONVERT(decimal(38,4),(SELECT COUNT_BIG(*) FROM mart.fact_sales f WHERE f.is_revenue_calculable=1
       AND (f.gross_amount IS NOT NULL OR f.discount_amount IS NOT NULL OR f.net_revenue IS NOT NULL) AND
       (f.gross_amount IS NULL OR f.discount_amount IS NULL OR f.net_revenue IS NULL
        OR ABS(f.gross_amount-CONVERT(decimal(20,6),CONVERT(decimal(12,0),f.quantity)*f.unit_price_used))>0.000001
        OR ABS(f.discount_amount-f.gross_amount*f.discount_raw)>0.000001
        OR ABS(f.net_revenue-(f.gross_amount-f.discount_amount))>0.000001)))
UNION ALL SELECT N'No revenue values on ineligible lines', 0,
    CONVERT(decimal(38,4),(SELECT COUNT_BIG(*) FROM mart.fact_sales WHERE is_revenue_calculable=0 AND (gross_amount IS NOT NULL OR discount_amount IS NOT NULL OR net_revenue IS NOT NULL)))
UNION ALL SELECT N'Gross total = discount total + net total', 0,
    CONVERT(decimal(38,4),ABS(COALESCE((SELECT SUM(gross_amount-discount_amount-net_revenue) FROM mart.fact_sales),0)));

SELECT check_name, expected, actual, CASE WHEN expected=actual THEN 'PASS' ELSE 'FAIL' END AS result
FROM @checks ORDER BY check_name;
IF EXISTS (SELECT 1 FROM @checks WHERE expected<>actual)
    THROW 53201, 'One or more mart checks failed. Review results above.', 1;
SELECT N'All mart checks passed' AS result;
GO
