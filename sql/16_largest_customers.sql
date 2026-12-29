-- Step 16. List the largest customers and how their spending changed.
-- Author: Peter Thompson

WITH customers AS (
    SELECT customer_id, string_agg(DISTINCT country, ', ') AS country,
           coalesce(sum(amount) FILTER (WHERE plan_year = 1), 0) AS year_1,
           coalesce(sum(amount) FILTER (WHERE plan_year = 2), 0) AS year_2,
           count(DISTINCT invoice) FILTER (WHERE plan_year = 1 AND is_sale) AS orders_1,
           count(DISTINCT invoice) FILTER (WHERE plan_year = 2 AND is_sale) AS orders_2
    FROM clean.revenue_lines WHERE customer_id IS NOT NULL
    GROUP BY customer_id
), ranked AS (
    SELECT *, rank() OVER (ORDER BY year_1 DESC) AS rank_1, rank() OVER (ORDER BY year_2 DESC) AS rank_2
    FROM customers
)
SELECT customer_id AS "Customer", country AS "Country", round(year_1) AS "Year 1 Revenue", round(year_2) AS "Year 2 Revenue",
       round(year_2 - year_1) AS "Change", rank_1 AS "Year 1 Rank", rank_2 AS "Year 2 Rank",
       orders_1 AS "Year 1 Orders", orders_2 AS "Year 2 Orders"
FROM ranked
WHERE rank_1 <= 10 OR rank_2 <= 10
ORDER BY year_1 + year_2 DESC;
