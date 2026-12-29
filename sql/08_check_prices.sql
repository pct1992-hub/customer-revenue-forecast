-- Step 8. Trap 5: zero, negative, and extreme prices.
-- Author: Peter Thompson
-- Counts exclude the overlap. "Extreme" means a product line priced at more than 20
-- times that product's middle price and worth at least 300 pounds.

WITH middle AS (
    SELECT stock_code, percentile_cont(0.5) WITHIN GROUP (ORDER BY price) AS middle_price
    FROM clean.order_lines
    WHERE NOT is_overlap AND price > 0 AND line_type = 'Product'
    GROUP BY stock_code
), labeled AS (
    SELECT l.*, middle_price, CASE
        WHEN price < 0 THEN '1. Negative Price: Bad Debt Entries'
        WHEN price = 0 AND quantity < 0 THEN '2. Zero Price, Stock Removed (No Customer)'
        WHEN price = 0 AND customer_id IS NULL THEN '3. Zero Price, Stock Added or Corrected (No Customer)'
        WHEN price = 0 THEN '4. Zero Price, Free Item Sent to a Customer'
        WHEN line_type = 'Product' AND price > 20 * middle_price AND abs(amount) >= 300 THEN '5. Extreme Price on a Product'
    END AS finding
    FROM clean.order_lines l LEFT JOIN middle USING (stock_code)
    WHERE NOT is_overlap
)
SELECT finding AS "Finding", count(*) AS "Rows", sum(quantity) AS "Units", round(sum(amount), 2) AS "Revenue",
       count(*) FILTER (WHERE customer_id IS NOT NULL) AS "Rows With a Customer",
       count(*) FILTER (WHERE description IS NULL) AS "Rows With No Description",
       CASE WHEN finding LIKE '5%' THEN string_agg(invoice || ': ' || quantity || ' x ' || round(price, 2) || ' (usual price ' || round(middle_price::numeric, 2) || ')', '; ' ORDER BY amount DESC) END AS "Detail"
FROM labeled
WHERE finding IS NOT NULL
GROUP BY finding
ORDER BY finding;
