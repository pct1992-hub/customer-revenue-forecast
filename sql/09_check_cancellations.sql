-- Step 9. Trap 3: match each canceled product line to an earlier order.
-- Author: Peter Thompson
-- A match needs the same customer, product, and price, ordered at or before the
-- cancellation. Lines with no match cannot be tied to an order in this data. Early in
-- the data, the original order was probably placed before December 2009.

WITH canceled AS (
    SELECT * FROM clean.order_lines
    WHERE is_cancellation AND line_type = 'Product' AND NOT is_overlap
), matches AS (
    SELECT c.line_id,
           bool_or(o.quantity = -c.quantity)  AS full_match,
           bool_or(o.quantity > -c.quantity)  AS part_match,
           min(c.invoice_time - o.invoice_time) FILTER (WHERE o.quantity = -c.quantity) AS wait
    FROM canceled c
    JOIN clean.order_lines o
      ON o.customer_id = c.customer_id AND o.stock_code = c.stock_code AND o.price = c.price
     AND o.invoice_time <= c.invoice_time AND NOT o.is_cancellation AND NOT o.is_overlap AND o.quantity > 0
    GROUP BY c.line_id
), labeled AS (
    SELECT c.*, CASE
        WHEN c.customer_id IS NULL             THEN '7. Cannot Match: No Customer Number'
        WHEN m.full_match AND wait <= interval '1 hour'  THEN '1. Whole Line, Canceled Within 1 Hour'
        WHEN m.full_match AND wait <= interval '1 day'   THEN '2. Whole Line, Canceled Within 1 Day'
        WHEN m.full_match                      THEN '3. Whole Line, Canceled Later'
        WHEN m.part_match                      THEN '4. Part of a Larger Line'
        WHEN m.line_id IS NOT NULL             THEN '5. Same Product and Price, but More Units Than One Line'
        ELSE '6. No Earlier Order Found'
    END AS result
    FROM canceled c LEFT JOIN matches m USING (line_id)
)
SELECT coalesce(result, 'All Canceled Product Lines') AS "Result",
       count(*) AS "Rows", round(sum(amount), 2) AS "Revenue",
       round(min(amount), 2) AS "Largest Single Line",
       count(*) FILTER (WHERE invoice_month = '2009-12-01') AS "Rows in December 2009"
FROM labeled
GROUP BY ROLLUP (result)
ORDER BY result IS NULL, result;
