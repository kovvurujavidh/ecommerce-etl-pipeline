-- =====================================================================
-- 02_load_staging.sql  -  EXTRACT & LOAD step
-- Loads the raw CSV exports from data/raw/ into the staging tables.
-- Nothing is transformed here: raw values land exactly as they are,
-- including duplicates, blanks and mixed date formats.
--
-- Run from the folder that contains data/ :
--   mysql --local-infile=1 -u <user> -p < sql/02_load_staging.sql
-- In MySQL Workbench: enable "Allow local infile" in the connection,
-- then run this script with the data/ folder as the working directory.
-- =====================================================================

USE ecommerce_dw;

SET GLOBAL local_infile = 1;

LOAD DATA LOCAL INFILE 'data/raw/orders.csv'
INTO TABLE stg_orders
FIELDS TERMINATED BY ',' ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 ROWS
(order_id, order_date, customer_id, product_id, quantity,
 unit_price, discount_pct, payment_method, channel, shipping_status);

LOAD DATA LOCAL INFILE 'data/raw/customers.csv'
INTO TABLE stg_customers
FIELDS TERMINATED BY ',' ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 ROWS
(customer_id, customer_name, email, city, state, registration_date);

LOAD DATA LOCAL INFILE 'data/raw/products.csv'
INTO TABLE stg_products
FIELDS TERMINATED BY ',' ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 ROWS
(product_id, product_name, category, unit_price, cost_price);

LOAD DATA LOCAL INFILE 'data/raw/returns.csv'
INTO TABLE stg_returns
FIELDS TERMINATED BY ',' ENCLOSED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 ROWS
(return_id, order_id, return_date, reason, refund_amount);

SELECT 'stg_orders'     AS tbl, COUNT(*) AS rows_loaded FROM stg_orders
UNION ALL SELECT 'stg_customers', COUNT(*) FROM stg_customers
UNION ALL SELECT 'stg_products',  COUNT(*) FROM stg_products
UNION ALL SELECT 'stg_returns',   COUNT(*) FROM stg_returns;
