-- Step 14. Trap 2: how much revenue has no customer number, by year?
-- Author: Peter Thompson
-- Year 1 is December 2009 to November 2010. Year 2 is December 2010 to November 2011.

SELECT CASE WHEN plan_year IS NULL THEN 'Both Years' ELSE 'Year ' || plan_year END AS "Year",
       round(sum(amount)) AS "Net Revenue",
       round(sum(amount) FILTER (WHERE customer_id IS NOT NULL)) AS "With Customer Number",
       round(sum(amount) FILTER (WHERE customer_id IS NULL)) AS "No Customer Number",
       round(100 * sum(amount) FILTER (WHERE customer_id IS NULL) / sum(amount), 1) AS "No Customer Number (% of Revenue)",
       round(100.0 * count(*) FILTER (WHERE customer_id IS NULL) / count(*), 1) AS "No Customer Number (% of Rows)",
       count(DISTINCT customer_id) AS "Known Customers",
       round(sum(amount) FILTER (WHERE extract(month FROM invoice_month) IN (9, 10, 11)) / sum(amount) * 100, 1) AS "September to November (% of Revenue)"
FROM clean.revenue_lines
GROUP BY ROLLUP (plan_year)
ORDER BY plan_year NULLS LAST;
