
DROP VIEW IF EXISTS vw_monthly_sales;
CREATE VIEW vw_monthly_sales AS
SELECT 
    DATE_TRUNC('month', o.order_purchase_timestamp)::date AS order_month,
    COUNT(DISTINCT o.order_id) AS order_count,
    COUNT(DISTINCT c.customer_unique_id) AS customer_count,
    ROUND(SUM(p.order_value)) AS revenue
FROM orders o
JOIN customers c 
    ON c.customer_id = o.customer_id
JOIN (
    SELECT 
        order_id, 
        SUM(payment_value) AS order_value
    FROM order_payments
    GROUP BY order_id
) p 
    ON p.order_id = o.order_id
WHERE o.order_status = 'delivered'
  AND o.order_purchase_timestamp >= DATE '2017-01-01'
  AND o.order_purchase_timestamp <  DATE '2018-09-01'
GROUP BY 1;
