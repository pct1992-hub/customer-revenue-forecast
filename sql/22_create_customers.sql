-- Step 22. Build one row per known customer.
-- Author: Peter Thompson
-- An order is an invoice with at least one product sale. Cancellations and discounts
-- lower a customer's revenue but don't count as orders.
-- Size group (decision 3) uses the 12 months of each plan year: a large account placed at
-- least 4 orders, averaging at least 300 pounds. That is about one order a quarter, at or
-- above the size of a typical customer's average order.

DROP TABLE IF EXISTS clean.customers;

CREATE TABLE clean.customers AS
WITH orders AS (
    SELECT customer_id, plan_year, invoice, min(invoice_time) AS ordered, sum(amount) AS order_value
    FROM clean.revenue_lines
    WHERE is_sale AND customer_id IS NOT NULL
    GROUP BY customer_id, plan_year, invoice
), order_facts AS (
    SELECT customer_id,
           min(ordered)::date AS first_seen, max(ordered)::date AS last_order,
           count(*) AS orders, round(avg(order_value), 2) AS average_order,
           count(*) FILTER (WHERE plan_year = 1) AS orders_year_1,
           count(*) FILTER (WHERE plan_year = 2) AS orders_year_2,
           avg(order_value) FILTER (WHERE plan_year = 1) AS average_order_year_1,
           avg(order_value) FILTER (WHERE plan_year = 2) AS average_order_year_2
    FROM orders GROUP BY customer_id
), money AS (
    SELECT customer_id, sum(amount) AS revenue,
           coalesce(sum(amount) FILTER (WHERE plan_year = 1), 0) AS revenue_year_1,
           coalesce(sum(amount) FILTER (WHERE plan_year = 2), 0) AS revenue_year_2,
           (array_agg(country ORDER BY invoice_time DESC, line_id DESC))[1] AS country
    FROM clean.revenue_lines WHERE customer_id IS NOT NULL
    GROUP BY customer_id
)
SELECT m.customer_id, CASE m.country WHEN 'EIRE' THEN 'Ireland' WHEN 'RSA' THEN 'South Africa' WHEN 'USA' THEN 'United States' ELSE m.country END AS country,
       o.first_seen, o.last_order, coalesce(o.orders, 0) AS orders, o.average_order,
       coalesce(o.orders_year_1, 0) AS orders_year_1, coalesce(o.orders_year_2, 0) AS orders_year_2,
       m.revenue, m.revenue_year_1, m.revenue_year_2,
       CASE WHEN o.orders_year_1 >= 4 AND o.average_order_year_1 >= 300 THEN 'Large Account'
            WHEN o.orders_year_1 >= 1 THEN 'Small Account' END AS size_year_1,
       CASE WHEN o.orders_year_2 >= 4 AND o.average_order_year_2 >= 300 THEN 'Large Account'
            WHEN o.orders_year_2 >= 1 THEN 'Small Account' END AS size_year_2
FROM money m LEFT JOIN order_facts o USING (customer_id);

ALTER TABLE clean.customers ADD PRIMARY KEY (customer_id);

SELECT count(*) AS "Customers", count(*) FILTER (WHERE orders = 0) AS "Customers With Credits Only",
       count(*) FILTER (WHERE size_year_1 = 'Large Account') AS "Large Accounts, Year 1",
       count(*) FILTER (WHERE size_year_2 = 'Large Account') AS "Large Accounts, Year 2",
       round(sum(revenue), 2) AS "Revenue"
FROM clean.customers;
