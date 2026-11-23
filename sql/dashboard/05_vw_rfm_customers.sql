
DROP VIEW IF EXISTS vw_rfm_customers;
CREATE VIEW vw_rfm_customers AS
WITH snap AS (
    SELECT MAX(order_purchase_timestamp)::date + 1 AS snapshot_date
    FROM orders
    WHERE order_status = 'delivered'
      AND order_purchase_timestamp >= DATE '2017-01-01'
      AND order_purchase_timestamp <  DATE '2018-09-01'
),
payments AS (
    SELECT 
        order_id, 
        SUM(payment_value) AS order_value
    FROM order_payments
    GROUP BY order_id
),
customer_metrics AS (
    SELECT 
        c.customer_unique_id,
        COUNT(DISTINCT o.order_purchase_timestamp::date) AS frequency,
        SUM(p.order_value) AS monetary,
        (SELECT snapshot_date FROM snap) - MAX(o.order_purchase_timestamp)::date AS recency_days
    FROM orders o
    JOIN customers c 
        ON c.customer_id = o.customer_id
    JOIN payments p  
        ON p.order_id = o.order_id
    WHERE o.order_status = 'delivered'
      AND o.order_purchase_timestamp >= DATE '2017-01-01'
      AND o.order_purchase_timestamp <  DATE '2018-09-01'
    GROUP BY c.customer_unique_id
),
scored AS (
    SELECT 
        *,
        NTILE(4) OVER (ORDER BY recency_days DESC) AS r_score,
        NTILE(4) OVER (ORDER BY monetary) AS m_score
    FROM customer_metrics
),
labeled AS (
    SELECT 
        *,
        CASE
            WHEN frequency >= 2 THEN '1. Repeat buyer'
            WHEN r_score >= 3 AND m_score >= 3 THEN '2. Relatively recent & high value'
            WHEN r_score <= 2 AND m_score >= 3 THEN '3. Relatively lapsed & high value (win-back)'
            WHEN r_score >= 3 THEN '4. Relatively recent & low value'
            ELSE '5. Relatively lapsed & low value'
        END AS segment
    FROM scored
)
SELECT 
    customer_unique_id, 
    frequency, 
    monetary, 
    recency_days, 
    r_score, 
    m_score, 
    segment
FROM labeled;
