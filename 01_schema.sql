-- =====================================================================
-- 01_schema.sql  |  E-Commerce Analytics  |  SQLite (portable to PostgreSQL)
-- =====================================================================

DROP TABLE IF EXISTS order_items;
DROP TABLE IF EXISTS orders;
DROP TABLE IF EXISTS products;
DROP TABLE IF EXISTS customers;

CREATE TABLE customers (
    customer_id          INTEGER PRIMARY KEY,
    first_name           TEXT,
    city                 TEXT,
    state                TEXT,
    signup_date          DATE NOT NULL,
    acquisition_channel  TEXT,
    age                  INTEGER
);

CREATE TABLE products (
    product_id    INTEGER PRIMARY KEY,
    product_name  TEXT NOT NULL,
    category      TEXT NOT NULL,
    unit_price    REAL NOT NULL,
    unit_cost     REAL NOT NULL
);

-- No primary key on orders on purpose: raw load may contain duplicates,
-- which are found and removed in 02_data_quality_checks.sql
CREATE TABLE orders_raw (
    order_id        INTEGER,
    customer_id     INTEGER,
    order_date      DATE,
    status          TEXT,
    payment_method  TEXT,
    discount_pct    REAL
);

CREATE TABLE order_items (
    order_item_id  INTEGER PRIMARY KEY,
    order_id       INTEGER NOT NULL,
    product_id     INTEGER NOT NULL,
    quantity       INTEGER NOT NULL,
    unit_price     REAL NOT NULL
);

CREATE INDEX idx_items_order   ON order_items(order_id);
CREATE INDEX idx_items_product ON order_items(product_id);
