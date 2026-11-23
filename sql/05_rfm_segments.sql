
DROP TABLE IF EXISTS rfm_customers;
CREATE TEMP TABLE rfm_customers AS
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
    frequency, monetary, 
    recency_days, 
    r_score, 
    m_score, 
    segment
FROM labeled;

-- 1. Segment summary: customer share vs revenue share
--    value_index = revenue share / customer share (value per customer vs the average)
SELECT 
    segment,
    COUNT(*) AS customers,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS customer_share_pct,
    ROUND(SUM(monetary)) AS revenue,
    ROUND(100.0 * SUM(monetary) / SUM(SUM(monetary)) OVER (), 1) AS revenue_share_pct,
    ROUND(AVG(monetary), 2) AS avg_monetary,
    ROUND(AVG(recency_days)) AS avg_recency_days,
    ROUND((SUM(monetary) / SUM(SUM(monetary)) OVER ()) / (COUNT(*)::numeric / SUM(COUNT(*)) OVER ()), 2) AS value_index
FROM rfm_customers
GROUP BY segment
ORDER BY segment;

-- 2. Value concentration: repeat buyers vs one-time high/low value customers
--    (high value = top half of monetary, m_score >= 3)
SELECT 
    CASE 
        WHEN frequency >= 2 THEN '1. repeat_buyer'
        WHEN m_score >= 3   THEN '2. one_time_high_value'
        ELSE '3. one_time_low_value'
    END AS value_group,
    COUNT(*) AS customers,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 1) AS customer_share_pct,
    ROUND(SUM(monetary)) AS revenue,
    ROUND(100.0 * SUM(monetary) / SUM(SUM(monetary)) OVER (), 1) AS revenue_share_pct,
    ROUND(AVG(monetary), 2) AS avg_monetary
FROM rfm_customers
GROUP BY 1
ORDER BY 1;

-- 3. Spend per shopping day: do repeat buyers buy smaller baskets?
--    (hypothesis to check: repeat buyers spend less per visit than one-time high-value buyers)
SELECT 
    segment,
    COUNT(*) AS customers,
    ROUND(AVG(frequency), 2) AS avg_shopping_days,
    ROUND(AVG(monetary), 2) AS avg_monetary,
    ROUND(SUM(monetary) / SUM(frequency), 2) AS value_per_shopping_day
FROM rfm_customers
GROUP BY segment
ORDER BY segment;

-- 4. Win-back scenario for segment 3 (relatively lapsed, high value).
--    The success rates (1-3%) are ASSUMPTIONS, not observed data: they are anchored on
--    the ~2% baseline repeat rate within 180 days. Validate with an A/B pilot with a
--    holdout group before investing.
WITH winback AS (
    SELECT 
        COUNT(*) AS segment_customers,
        AVG(monetary) AS avg_order_value
    FROM rfm_customers
    WHERE segment LIKE '3.%'
),
total AS (
    SELECT SUM(monetary) AS total_revenue
    FROM rfm_customers
)
SELECT 
    r.pct AS assumed_success_rate_pct,
    ROUND(w.segment_customers * r.pct / 100.0)                     AS customers_won_back,
    ROUND(w.segment_customers * r.pct / 100.0 * w.avg_order_value) AS extra_revenue,
    ROUND(100.0 * w.segment_customers * r.pct / 100.0 * w.avg_order_value / t.total_revenue, 2) AS pct_of_total_revenue
FROM winback w
CROSS JOIN total t
CROSS JOIN (VALUES (1::numeric), (2), (3)) AS r(pct)
ORDER BY r.pct;
