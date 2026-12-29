-- Step 10. Trap 3, continued: find orders that were reversed within one day.
-- Author: Peter Thompson
-- These look like typing mistakes. Netting them leaves revenue right, but the orders
-- would still distort order counts and order sizes, so both lines are set aside.
-- Two ways a line can be reversed:
--   1. A cancellation for the same customer, product, price, and quantity.
--   2. A "Manual" credit of at least 1,000 pounds for exactly the same amount and
--      customer. Without this rule, removing manual lines would leave the mistake in.
-- Each order line is paired with at most one cancellation.

DROP MATERIALIZED VIEW IF EXISTS clean.reversed_pairs;

CREATE MATERIALIZED VIEW clean.reversed_pairs AS
WITH lines AS (
    SELECT *, row_number() OVER (PARTITION BY invoice, customer_id, stock_code, price, quantity ORDER BY line_id) AS n
    FROM clean.order_lines
    WHERE NOT is_overlap AND price > 0 AND customer_id IS NOT NULL
), candidates AS (
    SELECT o.line_id AS order_line_id, c.line_id AS cancel_line_id, o.invoice_time AS ordered, c.invoice_time AS canceled,
           'Cancellation' AS reversed_by
    FROM lines c
    JOIN lines o ON o.customer_id = c.customer_id AND o.stock_code = c.stock_code AND o.price = c.price
                AND o.quantity = -c.quantity AND o.n = c.n
    WHERE c.is_cancellation AND c.line_type = 'Product' AND NOT o.is_cancellation
      AND o.invoice_time BETWEEN c.invoice_time - interval '1 day' AND c.invoice_time
    UNION ALL
    SELECT o.line_id, c.line_id, o.invoice_time, c.invoice_time, 'Manual Credit'
    FROM lines c
    JOIN lines o ON o.customer_id = c.customer_id AND o.amount = -c.amount
    WHERE c.is_cancellation AND c.line_type = 'Manual Adjustment' AND c.amount <= -1000
      AND o.line_type = 'Product' AND NOT o.is_cancellation
      AND o.invoice_time BETWEEN c.invoice_time - interval '1 day' AND c.invoice_time
), nearest_order AS (
    SELECT DISTINCT ON (cancel_line_id) * FROM candidates ORDER BY cancel_line_id, ordered DESC, order_line_id DESC
)
SELECT DISTINCT ON (order_line_id) * FROM nearest_order ORDER BY order_line_id, canceled, cancel_line_id;

SELECT p.reversed_by AS "Reversed By", o.invoice AS "Order", c.invoice AS "Reversal", o.customer_id AS "Customer",
       o.description AS "Product", o.quantity AS "Units", o.price AS "Price", round(o.amount, 2) AS "Amount",
       o.invoice_time AS "Ordered", c.invoice_time - o.invoice_time AS "Time to Reversal",
       count(*) OVER () AS "All Pairs", round(sum(o.amount) OVER (), 2) AS "Amount in All Pairs"
FROM clean.reversed_pairs p
JOIN clean.order_lines o ON o.line_id = p.order_line_id
JOIN clean.order_lines c ON c.line_id = p.cancel_line_id
ORDER BY o.amount DESC
LIMIT 15;
