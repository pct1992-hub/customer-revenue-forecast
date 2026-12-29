-- Step 24. Bridge revenue from year 1 to year 2.
-- Author: Peter Thompson
-- Lost: ordered in year 1 but not in year 2. New: first seen in year 2. The steps add up
-- exactly from year 1 revenue to year 2 revenue.

WITH labeled AS (
    SELECT *, revenue_year_2 - revenue_year_1 AS change,
           CASE WHEN orders_year_1 > 0 AND orders_year_2 = 0 THEN 2
                WHEN orders_year_1 > 0 AND revenue_year_2 < revenue_year_1 THEN 3
                WHEN orders_year_1 > 0 THEN 4
                WHEN orders_year_2 > 0 THEN 5
                ELSE 6 END AS step
    FROM clean.customers
), unidentified AS (
    SELECT sum(amount) FILTER (WHERE plan_year = 1) AS year_1, sum(amount) FILTER (WHERE plan_year = 2) AS year_2
    FROM clean.revenue_lines WHERE customer_id IS NULL
), totals AS (
    SELECT sum(amount) FILTER (WHERE plan_year = 1) AS year_1, sum(amount) FILTER (WHERE plan_year = 2) AS year_2
    FROM clean.revenue_lines
), steps (step, name) AS (
    VALUES (2, 'Lost Customers'), (3, 'Customers Who Spent Less'), (4, 'Customers Who Spent More'), (5, 'New Customers'), (6, 'Credits Only (No Orders)')
)
SELECT 1 AS "Step", 'Year 1 Revenue' AS "Name", NULL::bigint AS "Customers", round(year_1) AS "Amount" FROM totals
UNION ALL SELECT s.step, s.name, count(l.customer_id), round(coalesce(sum(l.change), 0)) FROM steps s LEFT JOIN labeled l USING (step) GROUP BY s.step, s.name
UNION ALL SELECT 7, 'Change in Revenue With No Customer Number', NULL, round(year_2 - year_1) FROM unidentified
UNION ALL SELECT 8, 'Year 2 Revenue', NULL, round(year_2) FROM totals
ORDER BY 1;
