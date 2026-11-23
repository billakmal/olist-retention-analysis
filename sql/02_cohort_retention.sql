
DROP TABLE IF EXISTS cohort_matrix;
CREATE TEMP TABLE cohort_matrix AS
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
  	SELECT 
		cohort_month, 
		COUNT(*) AS cohort_size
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
    	0,
    	((EXTRACT(YEAR  FROM DATE '2018-08-01') - EXTRACT(YEAR  FROM cs.cohort_month)) * 12
   		+ (EXTRACT(MONTH FROM DATE '2018-08-01') - EXTRACT(MONTH FROM cs.cohort_month)))::int
  	) AS g(month_offset)
),
activity AS (
  	SELECT 
		f.cohort_month,
        ((EXTRACT(YEAR  FROM d.order_month) - EXTRACT(YEAR  FROM f.cohort_month)) * 12
        + (EXTRACT(MONTH FROM d.order_month) - EXTRACT(MONTH FROM f.cohort_month)))::int AS month_offset,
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

-- 1. Full cohort matrix (long format)
SELECT 
	cohort_month, 
	month_offset, 
	active_customers, 
	cohort_size, 
	retention_pct
FROM cohort_matrix
ORDER BY 
	cohort_month, 
	month_offset;

-- 2. Weighted retention curve by cohort year, months 0-12
--    (sum of active customers / sum of cohort sizes, so large cohorts weigh more)
SELECT 
	cohort_year,
    month_offset,
    SUM(active_customers) AS active_customers,
    SUM(cohort_size) AS cohort_customers,
    ROUND(100.0 * SUM(active_customers) / SUM(cohort_size), 2) AS retention_pct
FROM cohort_matrix
WHERE month_offset BETWEEN 0 AND 12
GROUP BY cohort_year, month_offset
ORDER BY cohort_year, month_offset;

-- 3. Retention at months 1, 3, 6 and 12 per cohort year
--    (the denominator only includes cohorts that can be observed at that offset;
--     NULL = not observable yet)
SELECT 
	cohort_year,
    ROUND(100.0 * SUM(active_customers) FILTER (WHERE month_offset = 1)
        / NULLIF(SUM(cohort_size) FILTER (WHERE month_offset = 1), 0), 2) AS month_1_pct,
    ROUND(100.0 * SUM(active_customers) FILTER (WHERE month_offset = 3)
        / NULLIF(SUM(cohort_size) FILTER (WHERE month_offset = 3), 0), 2) AS month_3_pct,
	ROUND(100.0 * SUM(active_customers) FILTER (WHERE month_offset = 6)
        / NULLIF(SUM(cohort_size) FILTER (WHERE month_offset = 6), 0), 2) AS month_6_pct,
    ROUND(100.0 * SUM(active_customers) FILTER (WHERE month_offset = 12)
        / NULLIF(SUM(cohort_size) FILTER (WHERE month_offset = 12), 0), 2) AS month_12_pct
FROM cohort_matrix
GROUP BY cohort_year
ORDER BY cohort_year;

-- 4. Overall: share of customers with purchases on 2 or more different days
--    (no fixed observation window; later cohorts have had less time to return)
WITH customer_days AS (
  	SELECT 
		c.customer_unique_id,
        COUNT(DISTINCT o.order_purchase_timestamp::date) AS purchase_days
 	FROM orders o
  	JOIN customers c 
		ON c.customer_id = o.customer_id
  	WHERE o.order_status = 'delivered'
    	AND o.order_purchase_timestamp >= DATE '2017-01-01'
    	AND o.order_purchase_timestamp <  DATE '2018-09-01'
  	GROUP BY c.customer_unique_id
)
SELECT 
	COUNT(*) AS customers,
	COUNT(*) FILTER (WHERE purchase_days >= 2) AS repeat_customers,
    ROUND(100.0 * COUNT(*) FILTER (WHERE purchase_days >= 2) / COUNT(*), 2) AS repeat_rate_pct
FROM customer_days;
