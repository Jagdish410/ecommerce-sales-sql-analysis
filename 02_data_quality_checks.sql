-- =====================================================================
-- 02_data_quality_checks.sql  |  Profile, find issues, build clean tables
-- =====================================================================

-- 1) Row counts
SELECT 'customers' AS tbl, COUNT(*) AS rows FROM customers
UNION ALL SELECT 'products',    COUNT(*) FROM products
UNION ALL SELECT 'orders_raw',  COUNT(*) FROM orders_raw
UNION ALL SELECT 'order_items', COUNT(*) FROM order_items;

-- 2) Duplicate orders in the raw load
SELECT order_id, COUNT(*) AS copies
FROM orders_raw
GROUP BY order_id
HAVING COUNT(*) > 1
ORDER BY copies DESC;

-- 3) Missing values in customers
SELECT
    SUM(CASE WHEN city IS NULL OR TRIM(city) = '' THEN 1 ELSE 0 END) AS missing_city,
    SUM(CASE WHEN age  IS NULL THEN 1 ELSE 0 END)                    AS missing_age
FROM customers;

-- 4) Orphan check: order items pointing to non-existent orders/products
SELECT COUNT(*) AS orphan_items
FROM order_items oi
LEFT JOIN orders_raw o ON o.order_id = oi.order_id
LEFT JOIN products   p ON p.product_id = oi.product_id
WHERE o.order_id IS NULL OR p.product_id IS NULL;

-- 5) Clean orders table (de-duplicated using ROW_NUMBER)
DROP TABLE IF EXISTS orders;
CREATE TABLE orders AS
SELECT order_id, customer_id, order_date, status, payment_method, discount_pct
FROM (
    SELECT *,
           ROW_NUMBER() OVER (PARTITION BY order_id ORDER BY order_date) AS rn
    FROM orders_raw
)
WHERE rn = 1;

CREATE UNIQUE INDEX idx_orders_pk ON orders(order_id);
CREATE INDEX idx_orders_customer ON orders(customer_id);
CREATE INDEX idx_orders_date ON orders(order_date);

-- 6) Reusable view: one row per order line with revenue, cost and profit.
--    Revenue only counts Delivered orders (cancelled/returned excluded).
DROP VIEW IF EXISTS v_sales;
CREATE VIEW v_sales AS
SELECT
    o.order_id,
    o.customer_id,
    o.order_date,
    STRFTIME('%Y-%m', o.order_date)                     AS order_month,
    STRFTIME('%Y', o.order_date)                        AS order_year,
    o.payment_method,
    p.product_id,
    p.product_name,
    p.category,
    oi.quantity,
    oi.quantity * oi.unit_price * (1 - o.discount_pct / 100.0)           AS revenue,
    oi.quantity * p.unit_cost                                            AS cost,
    oi.quantity * oi.unit_price * (1 - o.discount_pct / 100.0)
        - oi.quantity * p.unit_cost                                      AS profit
FROM orders o
JOIN order_items oi ON oi.order_id = o.order_id
JOIN products    p  ON p.product_id = oi.product_id
WHERE o.status = 'Delivered';

-- 7) Sanity check: clean order count
SELECT COUNT(*) AS clean_orders, COUNT(DISTINCT order_id) AS distinct_orders FROM orders;
