
DROP VIEW IF EXISTS vw_delivery_repeat;
CREATE VIEW vw_delivery_repeat AS
WITH delivered AS (
    SELECT 
        c.customer_unique_id,
        o.order_id,
        o.order_purchase_timestamp AS purchased_at,
        o.order_delivered_customer_date AS delivered_at,
        o.order_estimated_delivery_date AS estimated_at
    FROM orders o
    JOIN customers c 
        ON c.customer_id = o.customer_id
    WHERE o.order_status = 'delivered'
),
first_order AS (
    SELECT DISTINCT ON (customer_unique_id) *
    FROM delivered
    ORDER BY 
    customer_unique_id, 
    purchased_at, 
    order_id
),
flagged AS (
    SELECT 
        f.*,
        EXISTS (
            SELECT 1
            FROM delivered d
            WHERE d.customer_unique_id = f.customer_unique_id
              AND d.purchased_at::date > f.purchased_at::date
              AND d.purchased_at <= f.purchased_at + INTERVAL '180 days'
        ) AS is_repeat_180d
    FROM first_order f
    WHERE f.purchased_at >= DATE '2017-01-01'
      AND f.purchased_at <  DATE '2018-03-01'
      AND f.delivered_at IS NOT NULL
),
reviews AS (
    SELECT 
        order_id, 
        AVG(review_score) AS review_score
    FROM order_reviews
    GROUP BY order_id
)
SELECT 
    CASE 
        WHEN f.delivered_at > f.estimated_at THEN 'late' 
        ELSE 'on_time' 
    END AS delivery_status,
    ROUND(r.review_score)::int AS review_score,
    COUNT(*) AS customers,
    SUM(f.is_repeat_180d::int) AS repeaters,
    ROUND(100.0 * AVG(f.is_repeat_180d::int), 2) AS repeat_180d_pct
FROM flagged f
LEFT JOIN reviews r 
    ON r.order_id = f.order_id
GROUP BY 1, 2;
