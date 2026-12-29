-- Step 21. Decision 3: do large and small customers behave differently?
-- Author: Peter Thompson
-- Groups customers by what they spent in year 1 only, so year 2 is a fair comparison.

WITH customers AS (
    SELECT customer_id,
           coalesce(sum(amount) FILTER (WHERE plan_year = 1), 0) AS year_1,
           coalesce(sum(amount) FILTER (WHERE plan_year = 2), 0) AS year_2,
           count(DISTINCT invoice) FILTER (WHERE plan_year = 1 AND is_sale) AS orders,
           coalesce(bool_or(plan_year = 2 AND is_sale), false) AS came_back
    FROM clean.revenue_lines WHERE customer_id IS NOT NULL
    GROUP BY customer_id
    HAVING bool_or(plan_year = 1 AND is_sale)
), grouped AS (
    SELECT *, CASE WHEN year_1 < 500 THEN 1 WHEN year_1 < 2000 THEN 2 WHEN year_1 < 10000 THEN 3 ELSE 4 END AS size
    FROM customers
)
SELECT CASE size WHEN 1 THEN 'Under 500 Pounds' WHEN 2 THEN '500 to 1,999' WHEN 3 THEN '2,000 to 9,999' WHEN 4 THEN '10,000 and Over' ELSE 'All Year 1 Customers' END AS "Year 1 Spending",
       count(*) AS "Customers",
       round(sum(year_1)) AS "Year 1 Revenue",
       round(100 * sum(year_1) / sum(sum(year_1)) OVER (PARTITION BY grouping(size)), 1) AS "% of Year 1 Revenue",
       round(avg(orders), 1) AS "Average Orders", round(sum(year_1) / sum(orders)) AS "Average Order Value",
       round(100.0 * avg(came_back::int), 1) AS "Ordered Again in Year 2 (%)",
       round(sum(year_2)) AS "Year 2 Revenue", round(100 * sum(year_2) / sum(year_1), 1) AS "Year 2 as % of Year 1"
FROM grouped
GROUP BY ROLLUP (size)
ORDER BY size NULLS LAST;
