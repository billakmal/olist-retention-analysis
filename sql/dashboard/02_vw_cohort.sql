
DROP VIEW IF EXISTS vw_cohort;
CREATE VIEW vw_cohort AS
WITH delivered AS (
    SELECT 
        c.customer_unique_id,
        DATE_TRUNC('month', o.order_purchase_timestamp)::date AS order_month
    FROM orders o
    JOIN customers c 
        ON c.customer_id = o.customer_id
    WHERE o.order_status = 'delivered'
),
first_purchase AS (
    SELECT 
        customer_unique_id, 
        MIN(order_month) AS cohort_month
    FROM delivered
    GROUP BY customer_unique_id
),
cohort_sizes AS (
    SELECT cohort_month, COUNT(*) AS cohort_size
    FROM first_purchase
    WHERE cohort_month >= DATE '2017-01-01'
      AND cohort_month <  DATE '2018-09-01'
    GROUP BY cohort_month
),
grid AS (
    SELECT 
        cs.cohort_month, 
        cs.cohort_size, 
        g.month_offset
    FROM cohort_sizes cs
    CROSS JOIN LATERAL generate_series(
        0, ((EXTRACT(YEAR  FROM DATE '2018-08-01') - EXTRACT(YEAR  FROM cs.cohort_month)) * 12 + (EXTRACT(MONTH FROM DATE '2018-08-01') - EXTRACT(MONTH FROM cs.cohort_month)))::int
    ) AS g(month_offset)
),
activity AS (
    SELECT 
        f.cohort_month,
        ((EXTRACT(YEAR  FROM d.order_month) - EXTRACT(YEAR  FROM f.cohort_month)) * 12 + (EXTRACT(MONTH FROM d.order_month) - EXTRACT(MONTH FROM f.cohort_month)))::int AS month_offset,
        COUNT(DISTINCT d.customer_unique_id) AS active_customers
    FROM delivered d
    JOIN first_purchase f 
        USING (customer_unique_id)
    WHERE d.order_month < DATE '2018-09-01'
    GROUP BY 1, 2
)
SELECT 
    g.cohort_month,
    EXTRACT(YEAR FROM g.cohort_month)::int AS cohort_year,
    g.month_offset,
    COALESCE(a.active_customers, 0) AS active_customers,
    g.cohort_size,
    ROUND(100.0 * COALESCE(a.active_customers, 0) / g.cohort_size, 2) AS retention_pct
FROM grid g
LEFT JOIN activity a
    ON a.cohort_month = g.cohort_month
    AND a.month_offset = g.month_offset;
