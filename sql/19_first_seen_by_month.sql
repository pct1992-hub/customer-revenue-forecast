-- Step 19. Trap 6: when was each customer first seen?
-- Author: Peter Thompson
-- Counts sales only, not cancellations. A customer first seen in the opening months was
-- probably already a customer, so this is not the same as a first purchase.

WITH orders AS (
    SELECT customer_id, invoice_month, sum(amount) AS revenue
    FROM clean.revenue_lines WHERE customer_id IS NOT NULL AND is_sale
    GROUP BY customer_id, invoice_month
), first_seen AS (
    SELECT customer_id, min(invoice_month) AS first_month FROM orders GROUP BY customer_id
), monthly AS (
    SELECT o.invoice_month, count(*) AS customers, count(*) FILTER (WHERE f.first_month = o.invoice_month) AS first_seen
    FROM orders o JOIN first_seen f USING (customer_id)
    GROUP BY o.invoice_month
)
SELECT to_char(invoice_month, 'YYYY-MM') AS "Month", customers AS "Customers Ordering", first_seen AS "First Seen This Month",
       round(100.0 * first_seen / customers, 1) AS "First Seen (% of Customers Ordering)",
       sum(first_seen) OVER (ORDER BY invoice_month) AS "Seen So Far"
FROM monthly
ORDER BY invoice_month;
