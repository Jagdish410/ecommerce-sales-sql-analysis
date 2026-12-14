-- =====================================================================
-- 03_business_analysis.sql  |  Business questions answered with SQL
-- Techniques: JOINs, CTEs, window functions, CASE, aggregation, cohorts, RFM
-- Run after 01_schema.sql and 02_data_quality_checks.sql
-- =====================================================================


-- Q1. Headline KPIs -----------------------------------------------------
-- Total revenue, profit, margin, orders, customers, AOV
SELECT
    ROUND(SUM(revenue), 0)                                   AS total_revenue,
    ROUND(SUM(profit), 0)                                    AS total_profit,
    ROUND(100.0 * SUM(profit) / SUM(revenue), 1)             AS profit_margin_pct,
    COUNT(DISTINCT order_id)                                 AS delivered_orders,
    COUNT(DISTINCT customer_id)                              AS active_customers,
    ROUND(SUM(revenue) / COUNT(DISTINCT order_id), 0)        AS avg_order_value
FROM v_sales;


-- Q2. Monthly revenue with month-over-month growth (LAG) ----------------
WITH monthly AS (
    SELECT order_month, SUM(revenue) AS revenue
    FROM v_sales
    GROUP BY order_month
)
SELECT
    order_month,
    ROUND(revenue, 0) AS revenue,
    ROUND(100.0 * (revenue - LAG(revenue) OVER (ORDER BY order_month))
          / LAG(revenue) OVER (ORDER BY order_month), 1) AS mom_growth_pct
FROM monthly
ORDER BY order_month;


-- Q3. Year-over-year growth by quarter ----------------------------------
WITH q AS (
    SELECT
        order_year,
        ((CAST(STRFTIME('%m', order_date) AS INTEGER) - 1) / 3) + 1 AS quarter,
        SUM(revenue) AS revenue
    FROM v_sales
    GROUP BY order_year, quarter
)
SELECT
    a.quarter,
    ROUND(a.revenue, 0) AS revenue_2024,
    ROUND(b.revenue, 0) AS revenue_2025,
    ROUND(100.0 * (b.revenue - a.revenue) / a.revenue, 1) AS yoy_growth_pct
FROM q a
JOIN q b ON a.quarter = b.quarter AND a.order_year = '2024' AND b.order_year = '2025'
ORDER BY a.quarter;


-- Q4. Category performance: revenue, profit, margin, revenue share ------
SELECT
    category,
    ROUND(SUM(revenue), 0)                                            AS revenue,
    ROUND(SUM(profit), 0)                                             AS profit,
    ROUND(100.0 * SUM(profit) / SUM(revenue), 1)                      AS margin_pct,
    ROUND(100.0 * SUM(revenue) / SUM(SUM(revenue)) OVER (), 1)        AS revenue_share_pct
FROM v_sales
GROUP BY category
ORDER BY revenue DESC;


-- Q5. Top 3 products in each category (RANK within partition) -----------
WITH ranked AS (
    SELECT
        category,
        product_name,
        SUM(revenue) AS revenue,
        RANK() OVER (PARTITION BY category ORDER BY SUM(revenue) DESC) AS rnk
    FROM v_sales
    GROUP BY category, product_name
)
SELECT category, product_name, ROUND(revenue, 0) AS revenue, rnk
FROM ranked
WHERE rnk <= 3
ORDER BY category, rnk;


-- Q6. Pareto: what share of revenue comes from the top 20% of customers? -
WITH cust AS (
    SELECT customer_id, SUM(revenue) AS revenue
    FROM v_sales
    GROUP BY customer_id
),
ranked AS (
    SELECT
        customer_id,
        revenue,
        NTILE(5) OVER (ORDER BY revenue DESC) AS quintile
    FROM cust
)
SELECT
    quintile,
    COUNT(*)                                                    AS customers,
    ROUND(SUM(revenue), 0)                                      AS revenue,
    ROUND(100.0 * SUM(revenue) / SUM(SUM(revenue)) OVER (), 1)  AS revenue_share_pct
FROM ranked
GROUP BY quintile
ORDER BY quintile;


-- Q7. Revenue by state and city (top 10 cities) -------------------------
SELECT
    c.state,
    COALESCE(NULLIF(TRIM(c.city), ''), 'Unknown') AS city,
    ROUND(SUM(s.revenue), 0)                      AS revenue,
    COUNT(DISTINCT s.customer_id)                 AS customers
FROM v_sales s
JOIN customers c ON c.customer_id = s.customer_id
GROUP BY c.state, city
ORDER BY revenue DESC
LIMIT 10;


-- Q8. Acquisition channel quality: customers, repeat rate, revenue/cust -
WITH cust_orders AS (
    SELECT customer_id, COUNT(DISTINCT order_id) AS orders, SUM(revenue) AS revenue
    FROM v_sales
    GROUP BY customer_id
)
SELECT
    c.acquisition_channel,
    COUNT(*)                                                         AS customers,
    ROUND(100.0 * SUM(CASE WHEN co.orders >= 2 THEN 1 ELSE 0 END)
          / COUNT(*), 1)                                             AS repeat_rate_pct,
    ROUND(AVG(co.revenue), 0)                                        AS avg_revenue_per_customer
FROM cust_orders co
JOIN customers c ON c.customer_id = co.customer_id
GROUP BY c.acquisition_channel
ORDER BY avg_revenue_per_customer DESC;


-- Q9. Order status & payment method breakdown (leakage analysis) --------
SELECT
    payment_method,
    COUNT(*)                                                                   AS orders,
    ROUND(100.0 * SUM(CASE WHEN status = 'Cancelled' THEN 1 ELSE 0 END) / COUNT(*), 1) AS cancel_rate_pct,
    ROUND(100.0 * SUM(CASE WHEN status = 'Returned'  THEN 1 ELSE 0 END) / COUNT(*), 1) AS return_rate_pct
FROM orders
GROUP BY payment_method
ORDER BY orders DESC;


-- Q10. Does discounting pay off? Margin by discount band ----------------
SELECT
    CASE WHEN o.discount_pct = 0 THEN '0% (none)'
         WHEN o.discount_pct <= 10 THEN '5-10%'
         ELSE '15-20%' END                                AS discount_band,
    COUNT(DISTINCT o.order_id)                            AS orders,
    ROUND(SUM(s.revenue) / COUNT(DISTINCT o.order_id), 0) AS avg_order_value,
    ROUND(100.0 * SUM(s.profit) / SUM(s.revenue), 1)      AS margin_pct
FROM orders o
JOIN v_sales s ON s.order_id = o.order_id
GROUP BY discount_band
ORDER BY MIN(o.discount_pct);


-- Q11. Customer retention: monthly cohort analysis ----------------------
-- Cohort = month of a customer's first delivered order.
-- Retention = % of cohort that ordered again N months later.
WITH first_order AS (
    SELECT customer_id, STRFTIME('%Y-%m', MIN(order_date)) AS cohort_month
    FROM v_sales
    GROUP BY customer_id
),
activity AS (
    SELECT DISTINCT s.customer_id, f.cohort_month, s.order_month
    FROM v_sales s
    JOIN first_order f ON f.customer_id = s.customer_id
),
cohort_size AS (
    SELECT cohort_month, COUNT(*) AS size FROM first_order GROUP BY cohort_month
),
retained AS (
    SELECT
        cohort_month,
        (CAST(SUBSTR(order_month, 1, 4) AS INTEGER) - CAST(SUBSTR(cohort_month, 1, 4) AS INTEGER)) * 12
        + (CAST(SUBSTR(order_month, 6, 2) AS INTEGER) - CAST(SUBSTR(cohort_month, 6, 2) AS INTEGER)) AS month_index,
        COUNT(DISTINCT customer_id) AS active_customers
    FROM activity
    GROUP BY cohort_month, month_index
)
SELECT
    r.cohort_month,
    cs.size AS cohort_size,
    ROUND(100.0 * MAX(CASE WHEN r.month_index = 1 THEN r.active_customers END) / cs.size, 1) AS m1_pct,
    ROUND(100.0 * MAX(CASE WHEN r.month_index = 3 THEN r.active_customers END) / cs.size, 1) AS m3_pct,
    ROUND(100.0 * MAX(CASE WHEN r.month_index = 6 THEN r.active_customers END) / cs.size, 1) AS m6_pct
FROM retained r
JOIN cohort_size cs ON cs.cohort_month = r.cohort_month
GROUP BY r.cohort_month, cs.size
ORDER BY r.cohort_month
LIMIT 12;


-- Q12. RFM customer segmentation ----------------------------------------
-- Recency, Frequency, Monetary scored 1-5 with NTILE, then labelled.
WITH rfm_base AS (
    SELECT
        customer_id,
        CAST(JULIANDAY('2025-12-31') - JULIANDAY(MAX(order_date)) AS INTEGER) AS recency_days,
        COUNT(DISTINCT order_id)                                              AS frequency,
        SUM(revenue)                                                          AS monetary
    FROM v_sales
    GROUP BY customer_id
),
scored AS (
    SELECT *,
        NTILE(5) OVER (ORDER BY recency_days DESC) AS r_score,   -- recent = 5
        NTILE(5) OVER (ORDER BY frequency)         AS f_score,
        NTILE(5) OVER (ORDER BY monetary)          AS m_score
    FROM rfm_base
),
segmented AS (
    SELECT *,
        CASE
            WHEN r_score >= 4 AND f_score >= 4 AND m_score >= 4 THEN 'Champions'
            WHEN r_score >= 3 AND f_score >= 3                  THEN 'Loyal Customers'
            WHEN r_score >= 4 AND f_score <= 2                  THEN 'New / Promising'
            WHEN r_score <= 2 AND f_score >= 4                  THEN 'At Risk (was loyal)'
            WHEN r_score <= 2 AND f_score <= 2                  THEN 'Lost / Hibernating'
            ELSE 'Needs Attention'
        END AS segment
    FROM scored
)
SELECT
    segment,
    COUNT(*)                                                   AS customers,
    ROUND(AVG(recency_days), 0)                                AS avg_recency_days,
    ROUND(AVG(frequency), 1)                                   AS avg_orders,
    ROUND(SUM(monetary), 0)                                    AS revenue,
    ROUND(100.0 * SUM(monetary) / SUM(SUM(monetary)) OVER (), 1) AS revenue_share_pct
FROM segmented
GROUP BY segment
ORDER BY revenue DESC;


-- Q13. Market basket: products most often bought together ---------------
SELECT
    p1.product_name AS product_a,
    p2.product_name AS product_b,
    COUNT(*)        AS times_bought_together
FROM order_items a
JOIN order_items b  ON a.order_id = b.order_id AND a.product_id < b.product_id
JOIN products p1    ON p1.product_id = a.product_id
JOIN products p2    ON p2.product_id = b.product_id
GROUP BY product_a, product_b
ORDER BY times_bought_together DESC
LIMIT 10;


-- Q14. Running total of revenue and 3-month moving average --------------
WITH monthly AS (
    SELECT order_month, SUM(revenue) AS revenue
    FROM v_sales
    GROUP BY order_month
)
SELECT
    order_month,
    ROUND(revenue, 0)                                                              AS revenue,
    ROUND(SUM(revenue) OVER (ORDER BY order_month), 0)                             AS cumulative_revenue,
    ROUND(AVG(revenue) OVER (ORDER BY order_month ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 0) AS moving_avg_3m
FROM monthly
ORDER BY order_month;


-- Q15. Days between a customer's first and second order -----------------
WITH ordered AS (
    SELECT
        customer_id,
        order_date,
        ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY order_date, order_id) AS rn
    FROM orders
    WHERE status = 'Delivered'
)
SELECT
    ROUND(AVG(JULIANDAY(o2.order_date) - JULIANDAY(o1.order_date)), 0) AS avg_days_to_second_order,
    COUNT(*) AS customers_with_repeat_purchase
FROM ordered o1
JOIN ordered o2 ON o1.customer_id = o2.customer_id AND o1.rn = 1 AND o2.rn = 2;
