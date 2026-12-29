-- Step 15. Trap 9: how much revenue comes from the largest customers?
-- Author: Peter Thompson
-- Customers are ranked again in each year by net revenue.

WITH customers AS (
    SELECT plan_year, customer_id, sum(amount) AS revenue
    FROM clean.revenue_lines WHERE customer_id IS NOT NULL
    GROUP BY plan_year, customer_id
), ranked AS (
    SELECT *, row_number() OVER (PARTITION BY plan_year ORDER BY revenue DESC, customer_id) AS place,
           count(*) OVER (PARTITION BY plan_year) AS customers,
           sum(revenue) OVER (PARTITION BY plan_year) AS known_revenue
    FROM customers
), all_revenue AS (
    SELECT plan_year, sum(amount) AS revenue FROM clean.revenue_lines GROUP BY plan_year
), sizes (n, size_group, cutoff) AS (
    VALUES (1, 'Largest Customer', NULL), (2, 'Top 10 Customers', NULL), (3, 'Top 1% of Customers', 0.01),
           (4, 'Top 10% of Customers', 0.10), (5, 'Top 50% of Customers', 0.50)
)
SELECT 'Year ' || r.plan_year AS "Year", s.size_group AS "Group", count(*) AS "Customers",
       round(sum(r.revenue)) AS "Revenue",
       round(100 * sum(r.revenue) / max(r.known_revenue), 1) AS "% of Known-Customer Revenue",
       round(100 * sum(r.revenue) / max(a.revenue), 1) AS "% of All Revenue"
FROM sizes s
JOIN ranked r ON r.place <= CASE s.n WHEN 1 THEN 1 WHEN 2 THEN 10 ELSE ceil(r.customers * s.cutoff) END
JOIN all_revenue a USING (plan_year)
GROUP BY r.plan_year, s.n, s.size_group
ORDER BY r.plan_year, s.n;
