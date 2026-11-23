
DROP VIEW IF EXISTS vw_repeat_category;
CREATE VIEW vw_repeat_category AS
WITH delivered AS (
    SELECT 
        c.customer_unique_id, 
        o.order_id, 
        o.order_purchase_timestamp AS purchased_at
    FROM orders o
    JOIN customers c 
        ON c.customer_id = o.customer_id
    WHERE o.order_status = 'delivered'
),
first_order AS (
    SELECT DISTINCT ON (customer_unique_id) 
        customer_unique_id, 
        order_id, 
        purchased_at
    FROM delivered
    ORDER BY 
        customer_unique_id, 
        purchased_at, 
        order_id
),
flagged AS (
    SELECT 
        f.customer_unique_id, 
        f.order_id,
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
),
order_category AS (
    SELECT 
        i.order_id,
        COALESCE(t.product_category_name_english,
        p.product_category_name,
        'unknown') AS category
    FROM order_items i
    JOIN products p 
        ON p.product_id = i.product_id
    LEFT JOIN product_category_name_translation t
        ON t.product_category_name = p.product_category_name
    WHERE i.order_item_id = 1
)
SELECT 
    oc.category,
    COUNT(*) AS customers,
    SUM(f.is_repeat_180d::int) AS repeaters,
    ROUND(100.0 * AVG(f.is_repeat_180d::int), 2) AS repeat_180d_pct
FROM flagged f
JOIN order_category oc 
    ON oc.order_id = f.order_id
GROUP BY oc.category;
