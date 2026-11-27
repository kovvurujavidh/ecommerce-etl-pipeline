-- =====================================================================
-- 03_transform_elt.sql  -  TRANSFORM (ELT) step
-- All cleaning happens INSIDE the database, on data that was already
-- loaded raw. This is the "EL" in ELT: Load first, transform later.
-- Handles: duplicates, blank ids, mixed date formats, bad quantities,
-- inconsistent category casing.
-- =====================================================================

USE ecommerce_dw;

-- ------------------------------------------------------------------
-- 1. De-duplicate raw orders (same order_id exported twice)
-- ------------------------------------------------------------------
DROP TEMPORARY TABLE IF EXISTS tmp_orders_dedup;
CREATE TEMPORARY TABLE tmp_orders_dedup AS
SELECT * FROM (
    SELECT o.*,
           ROW_NUMBER() OVER (PARTITION BY order_id
                              ORDER BY loaded_at, order_id) AS rn
    FROM stg_orders o
) ranked
WHERE ranked.rn = 1;

-- ------------------------------------------------------------------
-- 2. Type-cast + standardise: dates (two formats), numbers, blanks
-- ------------------------------------------------------------------
DROP TEMPORARY TABLE IF EXISTS tmp_orders_clean;
CREATE TEMPORARY TABLE tmp_orders_clean AS
SELECT
    TRIM(order_id)                                                    AS order_id,
    CASE
        WHEN TRIM(order_date) = '' THEN NULL
        WHEN order_date LIKE '%/%'
            THEN STR_TO_DATE(order_date, '%d/%m/%Y')
        ELSE STR_TO_DATE(order_date, '%Y-%m-%d')
    END                                                               AS order_date,
    NULLIF(TRIM(customer_id), '')                                    AS customer_id,
    TRIM(product_id)                                                  AS product_id,
    CAST(quantity AS SIGNED)                                          AS quantity,
    CAST(unit_price AS DECIMAL(12,2))                                 AS unit_price,
    CAST(COALESCE(discount_pct, 0) AS DECIMAL(5,2))                   AS discount_pct,
    TRIM(payment_method)                                              AS payment_method,
    TRIM(channel)                                                     AS channel,
    TRIM(shipping_status)                                             AS shipping_status,
    loaded_at
FROM tmp_orders_dedup;

-- ------------------------------------------------------------------
-- 3. Quarantine rows that fail business rules (kept for audit)
-- ------------------------------------------------------------------
DROP TABLE IF EXISTS dq_rejected_orders;
CREATE TABLE dq_rejected_orders AS
SELECT order_id, order_date, customer_id, product_id, quantity,
       CASE
           WHEN quantity <= 0           THEN 'quantity <= 0'
           WHEN order_date IS NULL      THEN 'missing / unparseable order_date'
           WHEN product_id = ''         THEN 'missing product_id'
       END AS reject_reason
FROM tmp_orders_clean
WHERE quantity <= 0
   OR order_date IS NULL
   OR product_id = '';

-- ------------------------------------------------------------------
-- 4. Rebuild dimensions (SCD-less full refresh)
-- ------------------------------------------------------------------
DELETE FROM fact_sales;
DELETE FROM dim_customer;          -- DELETE (not TRUNCATE): tables are FK parents of fact_sales
DELETE FROM dim_product;

INSERT INTO dim_customer
    (customer_id, customer_name, email, city, state, registration_date, is_unknown)
SELECT 'UNKNOWN', 'Unknown Customer', NULL, NULL, NULL, NULL, 1;

INSERT INTO dim_customer
    (customer_id, customer_name, email, city, state, registration_date, is_unknown)
SELECT DISTINCT
    TRIM(customer_id),
    TRIM(customer_name),
    NULLIF(TRIM(email), ''),
    TRIM(city),
    TRIM(state),
    STR_TO_DATE(registration_date, '%Y-%m-%d'),
    0
FROM stg_customers
WHERE TRIM(customer_id) <> ''
ON DUPLICATE KEY UPDATE
    customer_name = VALUES(customer_name),
    email         = VALUES(email),
    city          = VALUES(city),
    state         = VALUES(state);

INSERT INTO dim_product
    (product_id, product_name, category, unit_price, cost_price)
SELECT
    TRIM(product_id),
    TRIM(product_name),
    UPPER(TRIM(category)),                 -- 'electronics' -> 'ELECTRONICS'
    CAST(unit_price AS DECIMAL(12,2)),
    CAST(cost_price AS DECIMAL(12,2))
FROM (
    SELECT p.*,
           ROW_NUMBER() OVER (PARTITION BY product_id ORDER BY product_id) AS rn
    FROM stg_products p
) dedup
WHERE rn = 1
ON DUPLICATE KEY UPDATE
    product_name = VALUES(product_name),
    category     = VALUES(category),
    unit_price   = VALUES(unit_price),
    cost_price   = VALUES(cost_price);

-- ------------------------------------------------------------------
-- 5. Load the fact table from validated, clean rows only
-- ------------------------------------------------------------------
DELETE FROM fact_sales;

INSERT INTO fact_sales
    (order_id, order_date, customer_id, product_id, quantity, unit_price,
     discount_pct, line_revenue, order_year, order_month,
     payment_method, channel, shipping_status)
SELECT
    o.order_id,
    o.order_date,
    COALESCE(o.customer_id, 'UNKNOWN'),          -- blank id -> UNKNOWN member
    o.product_id,
    o.quantity,
    o.unit_price,
    o.discount_pct,
    ROUND(o.quantity * o.unit_price * (1 - o.discount_pct / 100), 2) AS line_revenue,
    YEAR(o.order_date),
    MONTH(o.order_date),
    o.payment_method,
    o.channel,
    o.shipping_status
FROM tmp_orders_clean o
JOIN dim_product p
  ON p.product_id = o.product_id
WHERE o.quantity > 0
  AND o.order_date IS NOT NULL;

-- ------------------------------------------------------------------
-- 6. Returns (cleared of orphans that fail validation)
-- ------------------------------------------------------------------
DELETE FROM fact_returns;

INSERT INTO fact_returns (return_id, order_id, return_date, reason, refund_amount)
SELECT DISTINCT
    TRIM(r.return_id),
    TRIM(r.order_id),
    CASE
        WHEN TRIM(r.return_date) = '' THEN NULL
        WHEN r.return_date LIKE '%/%'
            THEN STR_TO_DATE(r.return_date, '%d/%m/%Y')
        ELSE STR_TO_DATE(r.return_date, '%Y-%m-%d')
    END,
    TRIM(r.reason),
    CAST(r.refund_amount AS DECIMAL(12,2))
FROM stg_returns r
JOIN stg_orders o
  ON TRIM(o.order_id) = TRIM(r.order_id)      -- orphan returns never reach the DW
WHERE r.return_id IS NOT NULL;

-- ------------------------------------------------------------------
-- 7. Row-count audit: raw -> clean -> fact
-- ------------------------------------------------------------------
SELECT 'raw orders (staging)'               AS stage, COUNT(*) AS row_count FROM stg_orders
UNION ALL SELECT 'after de-duplication',           COUNT(*) FROM tmp_orders_dedup
UNION ALL SELECT 'rejected by business rules',     COUNT(*) FROM dq_rejected_orders
UNION ALL SELECT 'fact_sales (loaded)',            COUNT(*) FROM fact_sales;
