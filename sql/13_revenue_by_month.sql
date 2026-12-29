-- Step 13. Traps 2, 7, and 8: revenue by month, with and without a customer number.
-- Author: Peter Thompson
-- Compares each month with the same month a year earlier, because sales rise sharply
-- before Christmas.

WITH months AS (
    SELECT invoice_month,
           sum(amount) FILTER (WHERE is_sale)                 AS sales,
           sum(amount) FILTER (WHERE NOT is_sale)             AS cancellations,
           sum(amount)                                        AS net_revenue,
           sum(amount) FILTER (WHERE customer_id IS NOT NULL) AS identified,
           sum(amount) FILTER (WHERE customer_id IS NULL)     AS unidentified,
           count(DISTINCT customer_id) FILTER (WHERE is_sale) AS customers,
           count(DISTINCT invoice) FILTER (WHERE is_sale AND customer_id IS NOT NULL) AS orders
    FROM clean.revenue_lines
    GROUP BY invoice_month
)
SELECT to_char(invoice_month, 'YYYY-MM') AS "Month",
       round(sales) AS "Sales", round(cancellations) AS "Cancellations and Discounts", round(net_revenue) AS "Net Revenue",
       round(100 * (net_revenue / lag(net_revenue, 12) OVER w - 1), 1) AS "Change From Same Month Last Year (%)",
       round(identified) AS "With Customer Number",
       round(100 * (identified / lag(identified, 12) OVER w - 1), 1) AS "Change, With Customer Number (%)",
       round(unidentified) AS "No Customer Number",
       round(100 * unidentified / net_revenue, 1) AS "No Customer Number (% of Revenue)",
       customers AS "Customers Ordering", orders AS "Orders From Known Customers"
FROM months
WINDOW w AS (ORDER BY invoice_month)
ORDER BY invoice_month;
