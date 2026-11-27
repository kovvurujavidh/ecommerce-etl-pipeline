-- =====================================================================
-- 04_validation.sql  -  DATA QUALITY checks
-- Every check returns issue counts. After a successful run only the
-- expected issues remain (they exist in the raw feed on purpose);
-- any non-zero value outside that list means the pipeline broke.
-- Expected: V1 40 (duplicate export rows), V2 50 (blank customer),
--           V3 206 (bad quantity), V4 10 (missing date),
--           V5 12 (orphan returns) - all quarantined before the fact load.
-- =====================================================================

USE ecommerce_dw;

SELECT 'V1 duplicate order ids in staging'          AS check_name,
       COUNT(*) - COUNT(DISTINCT order_id)           AS issues_found
FROM stg_orders
UNION ALL
SELECT 'V2 orders with blank customer_id',
       COUNT(*) FROM stg_orders WHERE TRIM(customer_id) = ''
UNION ALL
SELECT 'V3 orders with quantity <= 0',
       COUNT(*) FROM stg_orders
WHERE CAST(quantity AS SIGNED) <= 0
UNION ALL
SELECT 'V4 orders with missing/invalid order_date',
       COUNT(*) FROM stg_orders
WHERE TRIM(order_date) = '' OR order_date NOT REGEXP '^[0-9]{2,4}[-/]'
UNION ALL
SELECT 'V5 returns whose order does not exist',
       COUNT(*) FROM stg_returns r
WHERE NOT EXISTS (SELECT 1 FROM stg_orders o
                  WHERE TRIM(o.order_id) = TRIM(r.order_id))
UNION ALL
SELECT 'V6 fact rows with UNKNOWN customer (expected)',
       COUNT(*) FROM fact_sales WHERE customer_id = 'UNKNOWN'
UNION ALL
SELECT 'V7 fact revenue mismatches vs recalculation',
       COUNT(*) FROM fact_sales
WHERE ABS(line_revenue -
           ROUND(quantity * unit_price * (1 - discount_pct / 100), 2)) > 0.01
UNION ALL
SELECT 'V8 fact rows with missing dimension',
       COUNT(*) FROM fact_sales f
LEFT JOIN dim_product p ON p.product_id = f.product_id
LEFT JOIN dim_customer c ON c.customer_id = f.customer_id
WHERE p.product_id IS NULL OR c.customer_id IS NULL
UNION ALL
SELECT 'V9 products with blank category after standardisation',
       COUNT(*) FROM dim_product WHERE category IS NULL OR category = ''
UNION ALL
SELECT 'V10 quarantined rows kept out of the fact table',
       COUNT(*) FROM dq_rejected_orders;
