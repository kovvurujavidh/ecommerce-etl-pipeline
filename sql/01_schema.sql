-- =====================================================================
-- 01_schema.sql  -  Landing (staging) + star schema for the e-commerce DW
-- Engine: MySQL 8.x
-- The staging tables are intentionally ALL VARCHAR: raw data is only
-- loaded (Extract & Load), all cleaning/casting happens later inside the
-- database, which is what makes this an ELT-style pipeline.
-- =====================================================================

CREATE DATABASE IF NOT EXISTS ecommerce_dw;
USE ecommerce_dw;

-- ------------------------------------------------- staging (raw landing)
DROP TABLE IF EXISTS stg_orders;
CREATE TABLE stg_orders (
    order_id        VARCHAR(50),
    order_date      VARCHAR(50),
    customer_id     VARCHAR(50),
    product_id      VARCHAR(50),
    quantity        VARCHAR(50),
    unit_price      VARCHAR(50),
    discount_pct    VARCHAR(50),
    payment_method  VARCHAR(50),
    channel         VARCHAR(50),
    shipping_status VARCHAR(50),
    loaded_at       TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

DROP TABLE IF EXISTS stg_customers;
CREATE TABLE stg_customers (
    customer_id       VARCHAR(50),
    customer_name     VARCHAR(200),
    email             VARCHAR(200),
    city              VARCHAR(100),
    state             VARCHAR(100),
    registration_date VARCHAR(50),
    loaded_at         TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

DROP TABLE IF EXISTS stg_products;
CREATE TABLE stg_products (
    product_id   VARCHAR(50),
    product_name VARCHAR(200),
    category     VARCHAR(100),
    unit_price   VARCHAR(50),
    cost_price   VARCHAR(50),
    loaded_at    TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

DROP TABLE IF EXISTS stg_returns;
CREATE TABLE stg_returns (
    return_id     VARCHAR(50),
    order_id      VARCHAR(50),
    return_date   VARCHAR(50),
    reason        VARCHAR(200),
    refund_amount VARCHAR(50),
    loaded_at     TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- ------------------------------------------------- star schema (curated)
DROP TABLE IF EXISTS fact_sales;
DROP TABLE IF EXISTS fact_returns;
DROP TABLE IF EXISTS dim_customer;
DROP TABLE IF EXISTS dim_product;

CREATE TABLE dim_customer (
    customer_id       VARCHAR(50) PRIMARY KEY,
    customer_name     VARCHAR(200),
    email             VARCHAR(200),
    city              VARCHAR(100),
    state             VARCHAR(100),
    registration_date DATE,
    is_unknown        TINYINT(1) DEFAULT 0      -- 1 = rows that arrived without a customer id
);

CREATE TABLE dim_product (
    product_id   VARCHAR(50) PRIMARY KEY,
    product_name VARCHAR(200),
    category     VARCHAR(100),                 -- standardised: TRIM + UPPER
    unit_price   DECIMAL(12,2),
    cost_price   DECIMAL(12,2)
);

CREATE TABLE fact_sales (
    sale_id         BIGINT PRIMARY KEY AUTO_INCREMENT,
    order_id        VARCHAR(50)     NOT NULL,
    order_date      DATE             NOT NULL,
    customer_id     VARCHAR(50),
    product_id      VARCHAR(50)     NOT NULL,
    quantity        INT              NOT NULL,
    unit_price      DECIMAL(12,2)    NOT NULL,
    discount_pct    DECIMAL(5,2)     NOT NULL DEFAULT 0,
    line_revenue    DECIMAL(14,2)    NOT NULL,
    order_year      SMALLINT         NOT NULL,
    order_month     TINYINT          NOT NULL,
    payment_method  VARCHAR(50),
    channel         VARCHAR(50),
    shipping_status VARCHAR(50),
    CONSTRAINT fk_fact_customer FOREIGN KEY (customer_id) REFERENCES dim_customer(customer_id),
    CONSTRAINT fk_fact_product  FOREIGN KEY (product_id)  REFERENCES dim_product(product_id)
);

CREATE INDEX idx_fact_date  ON fact_sales (order_date);
CREATE INDEX idx_fact_cust  ON fact_sales (customer_id);
CREATE INDEX idx_fact_prod  ON fact_sales (product_id);

-- Returns are kept in their own fact table; orphan returns (order_id that
-- does not exist in the raw feed) are filtered out during transformation.
CREATE TABLE fact_returns (
    return_id     VARCHAR(50)  PRIMARY KEY,
    order_id      VARCHAR(50)  NOT NULL,
    return_date   DATE,
    reason        VARCHAR(200),
    refund_amount DECIMAL(12,2)
);

CREATE INDEX idx_returns_order ON fact_returns (order_id);
