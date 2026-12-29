-- Step 20. Decision 2: how long can a customer be quiet and still come back?
-- Author: Peter Thompson
-- Looks at every customer who ordered in year 1, measures how long they had been quiet
-- on December 1, 2010, and counts who ordered again in the next 12 months.

WITH customers AS (
    SELECT customer_id,
           max(invoice_time) FILTER (WHERE plan_year = 1) AS last_order,
           count(DISTINCT invoice) FILTER (WHERE plan_year = 1) AS orders,
           sum(amount) FILTER (WHERE plan_year = 1) AS year_1,
           coalesce(sum(amount) FILTER (WHERE plan_year = 2), 0) AS year_2,
           bool_or(plan_year = 2) AS came_back
    FROM clean.revenue_lines
    WHERE customer_id IS NOT NULL AND is_sale
    GROUP BY customer_id
    HAVING bool_or(plan_year = 1)
), grouped AS (
    SELECT *, least(floor((date '2010-12-01' - last_order::date) / 91.25), 3)::int AS quarter_quiet FROM customers
)
SELECT CASE quarter_quiet WHEN 0 THEN 'Under 3 Months' WHEN 1 THEN '3 to 6 Months' WHEN 2 THEN '6 to 9 Months' WHEN 3 THEN '9 to 12 Months' ELSE 'All Year 1 Customers' END AS "Time Since Last Order",
       count(*) AS "Customers",
       round(100.0 * avg(came_back::int), 1) AS "Ordered Again Within 12 Months (%)",
       round(avg(orders), 1) AS "Average Year 1 Orders",
       round(sum(year_1)) AS "Year 1 Sales", round(sum(year_2)) AS "Year 2 Sales From the Same Customers"
FROM grouped
GROUP BY ROLLUP (quarter_quiet)
ORDER BY quarter_quiet NULLS LAST;
