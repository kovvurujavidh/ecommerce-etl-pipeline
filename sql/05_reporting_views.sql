-- =====================================================================
-- 05_reporting_views.sql  -  Reporting layer consumed by Power BI
-- These views are what the dashboards connect to.
-- =====================================================================

USE ecommerce_dw;

-- KPI headline: month-by-month sales performance
CREATE OR REPLACE VIEW v_monthly_revenue AS
SELECT
    order_year,
    order_month,
    DATE_FORMAT(order_date, '%Y-%m')        AS sales_month,
    COUNT(DISTINCT order_id)                AS orders,
    SUM(quantity)                           AS units_sold,
    ROUND(SUM(line_revenue), 2)             AS revenue,
    ROUND(SUM(line_revenue) / NULLIF(COUNT(DISTINCT order_id), 0), 2) AS avg_order_value
FROM fact_sales
GROUP BY order_year, order_month, DATE_FORMAT(order_date, '%Y-%m');

-- Category performance with in-category ranking (window function)
CREATE OR REPLACE VIEW v_top_products AS
SELECT
    p.category,
    p.product_id,
    p.product_name,
    SUM(f.quantity)                                              AS units_sold,
    ROUND(SUM(f.line_revenue), 2)                               AS revenue,
    ROUND(SUM(f.line_revenue) * p.cost_price / NULLIF(p.unit_price, 0)
          - SUM(f.quantity) * p.cost_price, 2)                   AS est_profit,
    DENSE_RANK() OVER (PARTITION BY p.category
                       ORDER BY SUM(f.line_revenue) DESC)        AS category_rank
FROM fact_sales f
JOIN dim_product p ON p.product_id = f.product_id
GROUP BY p.category, p.product_id, p.product_name, p.unit_price, p.cost_price;

-- Channel mix
CREATE OR REPLACE VIEW v_channel_performance AS
SELECT
    channel,
    COUNT(DISTINCT order_id)                AS orders,
    ROUND(SUM(line_revenue), 2)             AS revenue,
    ROUND(100 * SUM(line_revenue)
          / NULLIF((SELECT SUM(line_revenue) FROM fact_sales), 0), 2) AS revenue_share_pct
FROM fact_sales
GROUP BY channel;

-- Returns by reason (refund leakage)
CREATE OR REPLACE VIEW v_returns_summary AS
SELECT
    reason,
    COUNT(*)                                AS returns,
    ROUND(SUM(refund_amount), 2)            AS refunded_amount
FROM fact_returns
WHERE return_date IS NOT NULL
GROUP BY reason;

-- Single-row KPI summary for the dashboard header cards
CREATE OR REPLACE VIEW v_kpi_summary AS
SELECT
    (SELECT COUNT(DISTINCT order_id) FROM fact_sales)                     AS total_orders,
    (SELECT ROUND(SUM(line_revenue), 2) FROM fact_sales)                  AS total_revenue,
    (SELECT ROUND(SUM(line_revenue) / COUNT(DISTINCT order_id), 2)
       FROM fact_sales)                                                   AS avg_order_value,
    (SELECT COUNT(*) FROM fact_sales)                                     AS total_line_items,
    (SELECT COUNT(DISTINCT customer_id) FROM fact_sales
      WHERE customer_id <> 'UNKNOWN')                                     AS known_customers,
    (SELECT ROUND(SUM(refund_amount), 2) FROM fact_returns)               AS total_refunds;
