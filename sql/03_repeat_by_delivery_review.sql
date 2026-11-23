
DROP TABLE IF EXISTS first_orders_180d;
CREATE TEMP TABLE first_orders_180d AS
WITH delivered AS (
    SELECT 
        c.customer_unique_id,
        o.order_id,
        o.order_purchase_timestamp      AS purchased_at,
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
reviews AS (
    SELECT 
        order_id, 
        AVG(review_score) AS review_score
    FROM order_reviews
    GROUP BY order_id
)
SELECT 
    f.customer_unique_id,
    f.order_id,
    f.purchased_at,
    CASE 
        WHEN f.delivered_at > f.estimated_at THEN 'late' 
        ELSE 'on_time' 
    END AS delivery_status,
    ROUND(r.review_score)::int AS review_score,
    EXISTS (
        SELECT 1
        FROM delivered d
        WHERE d.customer_unique_id = f.customer_unique_id
          AND d.purchased_at::date > f.purchased_at::date
          AND d.purchased_at <= f.purchased_at + INTERVAL '180 days'
    ) AS is_repeat_180d
FROM first_order f
LEFT JOIN reviews r 
    ON r.order_id = f.order_id
WHERE f.purchased_at >= DATE '2017-01-01'
  AND f.purchased_at <  DATE '2018-03-01'
  AND f.delivered_at IS NOT NULL;

-- 1. Overall 180-day repeat rate
SELECT 
    COUNT(*) AS customers,
    SUM(is_repeat_180d::int) AS repeaters,
    ROUND(100.0 * AVG(is_repeat_180d::int), 2) AS repeat_rate_pct
FROM first_orders_180d;

-- 2. Repeat rate by delivery status
SELECT 
    delivery_status,
    COUNT(*) AS customers,
    SUM(is_repeat_180d::int) AS repeaters,
    ROUND(100.0 * AVG(is_repeat_180d::int), 2) AS repeat_rate_pct
FROM first_orders_180d
GROUP BY delivery_status
ORDER BY delivery_status;

-- 3. Late vs on-time: two-proportion z-test, 95% CI and practical impact
--    difference = on_time - late, in percentage points.
--    A CI that includes 0 means the difference is not statistically distinguishable from 0.
WITH grp AS (
    SELECT 
        delivery_status,
        COUNT(*) AS customers,
        SUM(is_repeat_180d::int) AS repeaters
    FROM first_orders_180d
    GROUP BY delivery_status
),
late AS (SELECT customers AS n1, repeaters AS x1 FROM grp WHERE delivery_status = 'late'),
ontime AS (SELECT customers AS n2, repeaters AS x2 FROM grp WHERE delivery_status = 'on_time'),
calc AS (
    SELECT 
        n1, 
        n2,
        x1::numeric / n1 AS p_late,
        x2::numeric / n2 AS p_on_time,
        (x1 + x2)::numeric / (n1 + n2) AS p_pooled,
        SQRT((x1::numeric / n1) * (1 - x1::numeric / n1) / n1 + (x2::numeric / n2) * (1 - x2::numeric / n2) / n2) AS se_diff
    FROM late, ontime
)
SELECT 
    n1 AS late_customers,
    n2 AS on_time_customers,
    ROUND(100 * p_late, 2) AS late_repeat_pct,
    ROUND(100 * p_on_time, 2) AS on_time_repeat_pct,
    ROUND(100 * (p_on_time - p_late), 2) AS difference_pp,
    ROUND((p_on_time - p_late) / SQRT(p_pooled * (1 - p_pooled) * (1.0 / n1 + 1.0 / n2)), 2) AS z_score,
    ROUND(100 * ((p_on_time - p_late) - 1.96 * se_diff), 2) AS ci95_low_pp,
    ROUND(100 * ((p_on_time - p_late) + 1.96 * se_diff), 2) AS ci95_high_pp,
    -- extra repeaters if every late order behaved like an on-time order
    ROUND(n1 * (p_on_time - p_late)) AS extra_repeaters_point_estimate,
    ROUND(n1 * ((p_on_time - p_late) + 1.96 * se_diff)) AS extra_repeaters_at_ci_upper
FROM calc;

-- 4. Review score distribution by delivery status
--    (among customers whose first order has a review)
SELECT 
    delivery_status,
    COUNT(*) AS customers_with_review,
    ROUND(100.0 * COUNT(*) FILTER (WHERE review_score = 1) / COUNT(*), 1) AS score_1_pct,
    ROUND(100.0 * COUNT(*) FILTER (WHERE review_score = 5) / COUNT(*), 1) AS score_5_pct
FROM first_orders_180d
WHERE review_score IS NOT NULL
GROUP BY delivery_status
ORDER BY delivery_status;

-- 5. Repeat rate by review score (all customers with a review)
SELECT 
    review_score,
    COUNT(*) AS customers,
    SUM(is_repeat_180d::int) AS repeaters,
    ROUND(100.0 * AVG(is_repeat_180d::int), 2) AS repeat_rate_pct
FROM first_orders_180d
WHERE review_score IS NOT NULL
GROUP BY review_score
ORDER BY review_score;

-- 6. On-time orders only: review score 5 vs below 5 (z-test, controls for lateness)
WITH grp AS (
    SELECT 
        CASE 
            WHEN review_score = 5 THEN 'score_5' 
            ELSE 'score_below_5' 
        END AS review_group,
        COUNT(*) AS customers,
        SUM(is_repeat_180d::int) AS repeaters
  FROM first_orders_180d
  WHERE delivery_status = 'on_time'
    AND review_score IS NOT NULL
  GROUP BY 1
),
low AS (SELECT customers AS n1, repeaters AS x1 FROM grp WHERE review_group = 'score_below_5'),
high AS (SELECT customers AS n2, repeaters AS x2 FROM grp WHERE review_group = 'score_5'),
calc AS (
  SELECT 
    n1, 
    n2,
    x1::numeric / n1 AS p_below_5,
    x2::numeric / n2 AS p_score_5,
    (x1 + x2)::numeric / (n1 + n2) AS p_pooled
  FROM low, high
)
SELECT 
    n1 AS below_5_customers,
    n2 AS score_5_customers,
    ROUND(100 * p_below_5, 2) AS below_5_repeat_pct,
    ROUND(100 * p_score_5, 2) AS score_5_repeat_pct,
    ROUND(100 * (p_score_5 - p_below_5), 2) AS difference_pp,
    ROUND((p_score_5 - p_below_5) / SQRT(p_pooled * (1 - p_pooled) * (1.0 / n1 + 1.0 / n2)), 2) AS z_score
FROM calc;

-- 7. Delivery status x review score (reference only: cells with few customers are
--    noise, e.g. late orders with score 2 or 3; do not interpret them individually)
SELECT 
    delivery_status,
    review_score,
    COUNT(*) AS customers,
    SUM(is_repeat_180d::int) AS repeaters,
    ROUND(100.0 * AVG(is_repeat_180d::int), 2) AS repeat_rate_pct
FROM first_orders_180d
WHERE review_score IS NOT NULL
GROUP BY 
    delivery_status, 
    review_score
ORDER BY 
    delivery_status, 
    review_score;
