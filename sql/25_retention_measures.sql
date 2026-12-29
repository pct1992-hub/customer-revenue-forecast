-- Step 25. The retention measures finance teams use, by size group.
-- Author: Peter Thompson
-- Customer retention: the share of year 1 customers who ordered again in year 2.
-- Gross revenue retention: year 1 revenue kept, counting losses and decreases but not
--   increases.
-- Net revenue retention: year 2 revenue from year 1 customers, as a share of their year 1
--   revenue. This counts increases too.

SELECT coalesce(size_year_1, 'All Known Customers') AS "Group",
       count(*) AS "Year 1 Customers",
       round(sum(revenue_year_1)) AS "Year 1 Revenue",
       round(100 * sum(revenue_year_1) / sum(sum(revenue_year_1)) OVER (PARTITION BY grouping(size_year_1)), 1) AS "% of Known-Customer Revenue",
       round(100.0 * avg((orders_year_2 > 0)::int), 1) AS "Customer Retention (%)",
       round(100 * sum(greatest(least(revenue_year_1, revenue_year_2), 0)) / sum(greatest(revenue_year_1, 0)), 1) AS "Gross Revenue Retention (%)",
       round(100 * sum(revenue_year_2) / sum(revenue_year_1), 1) AS "Net Revenue Retention (%)"
FROM clean.customers
WHERE orders_year_1 > 0
GROUP BY ROLLUP (size_year_1)
ORDER BY size_year_1 NULLS LAST;
