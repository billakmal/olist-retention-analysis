
DROP TABLE IF EXISTS first_orders_category;
CREATE TEMP TABLE first_orders_category AS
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
    SELECT i.order_id,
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
    f.customer_unique_id, 
    f.order_id, 
    oc.category, 
    f.is_repeat_180d
FROM flagged f
JOIN order_category oc 
    ON oc.order_id = f.order_id;

-- 1. Repeat rate per category with 95% CI and z-score against the pooled average.
--    Only categories with >= 300 customers. Because ~24 categories are compared at once,
--    use a Bonferroni-corrected two-sided threshold (alpha = 0.05 / k):
--      k = 20 -> |z| >= 3.02,  k = 24 -> |z| >= 3.08,  k = 30 -> |z| >= 3.14
--    Set z_threshold below to match categories_tested in the output.
--    Rank is NOT meaningful between categories whose CIs overlap: group them instead.
WITH cat AS (
    SELECT category,
        COUNT(*) AS customers,
        SUM(is_repeat_180d::int) AS repeaters
    FROM first_orders_category
    GROUP BY category
    HAVING COUNT(*) >= 300
),
avg_rate AS (
    SELECT 
        SUM(repeaters)::numeric / SUM(customers) AS p,
        COUNT(*) AS categories_tested
    FROM cat
),
params AS (
  SELECT 3.08::numeric AS z_threshold
),
rates AS (
    SELECT 
        c.category, 
        c.customers, 
        c.repeaters,
        c.repeaters::numeric / c.customers AS rate,
        a.p, 
        a.categories_tested, 
        pr.z_threshold
    FROM cat c
    CROSS JOIN avg_rate a
    CROSS JOIN params pr
)
SELECT 
    category,
    customers,
    repeaters,
    ROUND(100 * rate, 2) AS repeat_rate_pct,
    ROUND(100 * GREATEST(0, rate - 1.96 * SQRT(rate * (1 - rate) / customers)), 2) AS ci95_low_pct,
    ROUND(100 * (rate + 1.96 * SQRT(rate * (1 - rate) / customers)), 2) AS ci95_high_pct,
    ROUND((rate - p) / SQRT(p * (1 - p) / customers), 2) AS z_vs_average,
    ABS((rate - p) / SQRT(p * (1 - p) / customers)) >= z_threshold AS passes_bonferroni,
    categories_tested
FROM rates
ORDER BY z_vs_average DESC;

-- 2. Coverage: how much of the cohort sits in the categories shown above
WITH cat AS (
    SELECT category, COUNT(*) AS customers
    FROM first_orders_category
    GROUP BY category
)
SELECT 
    SUM(customers) AS customers_in_cohort,
    SUM(customers) FILTER (WHERE customers >= 300) AS customers_in_tested_categories,
    ROUND(100.0 * SUM(customers) FILTER (WHERE customers >= 300) / SUM(customers), 1) AS coverage_pct
FROM cat;
