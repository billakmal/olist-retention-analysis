-- 1. Row counts per table (compare with the row counts of the source CSV files)
SELECT
    'orders' AS table_name, 
    COUNT(*) AS row_count 
FROM orders
UNION ALL 
SELECT 
    'customers',
    COUNT(*) 
FROM customers
UNION ALL 
SELECT 
    'order_items',
    COUNT(*) 
FROM order_items
UNION ALL 
SELECT 
    'order_payments',
    COUNT(*) 
FROM order_payments
UNION ALL 
SELECT 
    'order_reviews',
    COUNT(*) 
FROM order_reviews
UNION ALL 
SELECT 
    'products',
    COUNT(*) 
FROM products
UNION ALL 
SELECT 
    'product_category_name_translation',
    COUNT(*) 
FROM product_category_name_translation;

-- 2. Data types of the date columns in orders (must be timestamp, not text)
SELECT 
    column_name, 
    data_type
FROM information_schema.columns
WHERE table_schema = 'public'
  AND table_name = 'orders'
  AND column_name LIKE 'order_%';

-- 3. Key uniqueness
SELECT 
    COUNT(*) AS order_rows,
    COUNT(DISTINCT order_id) AS distinct_orders
FROM orders;

-- customer_id is unique per ORDER; customer_unique_id identifies the PERSON.
-- COUNT without DISTINCT only counts rows, so DISTINCT is the meaningful number.
SELECT COUNT(*) AS customer_rows,
    COUNT(DISTINCT customer_id) AS distinct_customer_ids,
    COUNT(DISTINCT customer_unique_id) AS distinct_customers
FROM customers;

-- 4. People with more than one customer_id (they placed more than one order)
SELECT COUNT(*) AS customers_with_multiple_ids
FROM (
    SELECT customer_unique_id
    FROM customers
    GROUP BY customer_unique_id
    HAVING COUNT(*) > 1
) multi;

-- 5. Referential integrity
SELECT COUNT(*) AS orders_without_customer
FROM orders o
LEFT JOIN customers c 
    ON c.customer_id = o.customer_id
WHERE c.customer_id IS NULL;

-- Delivered orders with no payment row are dropped by the JOIN in vw_rfm_customers
SELECT COUNT(*) AS delivered_orders_without_payment
FROM orders o
LEFT JOIN order_payments p 
    ON p.order_id = o.order_id
WHERE o.order_status = 'delivered'
  AND p.order_id IS NULL;

SELECT COUNT(*) AS items_without_product
FROM order_items i
LEFT JOIN products p 
    ON p.product_id = i.product_id
WHERE p.product_id IS NULL;

-- 6. Order status distribution (the analysis only uses 'delivered')
SELECT 
    order_status, 
    COUNT(*) AS order_count
FROM orders
GROUP BY order_status
ORDER BY order_count DESC;

-- 7. Chronology checks on delivered orders
SELECT 
    COUNT(*) FILTER (WHERE order_delivered_customer_date IS NULL) AS missing_delivery_date,
    COUNT(*) FILTER (WHERE order_delivered_customer_date < order_purchase_timestamp) AS delivered_before_purchase
FROM orders
WHERE order_status = 'delivered';

-- 8. Time coverage: orders per month
--    (decides the analysis window of Jan 2017 - Aug 2018; 2016 is sparse and
--     the end of 2018 is incomplete)
SELECT 
    TO_CHAR(order_purchase_timestamp, 'YYYY-MM') AS order_month,
    COUNT(*) AS order_count
FROM orders
GROUP BY order_month
ORDER BY order_month;

-- 9. Product category quality
SELECT 
    COUNT(*) FILTER (WHERE p.product_category_name IS NULL) AS products_without_category,
    COUNT(*) FILTER (WHERE p.product_category_name IS NOT NULL AND t.product_category_name IS NULL) AS categories_without_translation
FROM products p
LEFT JOIN product_category_name_translation t
    ON t.product_category_name = p.product_category_name;

-- 10. Orders with more than one review (views use AVG(review_score) per order)
SELECT COUNT(*) AS orders_with_multiple_reviews
FROM (
    SELECT order_id
    FROM order_reviews
    GROUP BY order_id
    HAVING COUNT(*) > 1
) multi;
