-- Step 23. Group customers by the month they were first seen, and follow each group.
-- Author: Peter Thompson
-- "Months since" is 0 in the first-seen month. The December 2009 group is mostly
-- customers who were already buying, so don't read it as new customers.
-- Credits from customers who never placed an order in this data are left out.

DROP TABLE IF EXISTS clean.cohorts;

CREATE TABLE clean.cohorts AS
WITH first_seen AS (
    SELECT customer_id, date_trunc('month', first_seen)::date AS first_month
    FROM clean.customers WHERE first_seen IS NOT NULL
), sizes AS (
    SELECT first_month, count(*) AS group_size FROM first_seen GROUP BY first_month
), grid AS (
    SELECT s.first_month, s.group_size, m::date AS month
    FROM sizes s CROSS JOIN LATERAL generate_series(s.first_month, date '2011-11-01', interval '1 month') AS m
), activity AS (
    SELECT f.first_month, l.invoice_month AS month, sum(l.amount) AS revenue,
           count(DISTINCT l.customer_id) FILTER (WHERE l.is_sale) AS customers_ordering
    FROM clean.revenue_lines l JOIN first_seen f USING (customer_id)
    GROUP BY f.first_month, l.invoice_month
)
SELECT g.first_month, g.month,
       ((extract(year FROM g.month) - extract(year FROM g.first_month)) * 12 + extract(month FROM g.month) - extract(month FROM g.first_month))::int AS months_since,
       g.group_size, coalesce(a.customers_ordering, 0) AS customers_ordering, coalesce(a.revenue, 0) AS revenue
FROM grid g LEFT JOIN activity a USING (first_month, month);

SELECT to_char(first_month, 'YYYY-MM') AS "First Seen", to_char(month, 'YYYY-MM') AS "Month", months_since AS "Months Since",
       group_size AS "Customers in Group", customers_ordering AS "Customers Ordering", round(revenue, 2) AS "Revenue"
FROM clean.cohorts
ORDER BY first_month, month;
