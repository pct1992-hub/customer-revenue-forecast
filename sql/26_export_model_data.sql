-- Step 26. Save the tables the R models read.
-- Author: Peter Thompson
-- Run in pgAdmin's PSQL Tool from the project folder. These files keep the original
-- customer numbers, so they stay on this computer (data/interim is not in Git).

\copy (SELECT customer_id, invoice_time::date AS order_date, count(DISTINCT invoice) AS orders, sum(amount) AS sales FROM clean.revenue_lines WHERE is_sale AND customer_id IS NOT NULL GROUP BY 1, 2 ORDER BY 1, 2) TO 'data/interim/customer_days.csv' WITH (FORMAT csv, HEADER)
\copy (SELECT customer_id, invoice_month AS month, sum(amount) AS revenue, coalesce(sum(amount) FILTER (WHERE is_sale), 0) AS sales, count(DISTINCT invoice) FILTER (WHERE is_sale) AS orders, count(DISTINCT stock_code) FILTER (WHERE is_sale) AS products FROM clean.revenue_lines WHERE customer_id IS NOT NULL GROUP BY 1, 2 ORDER BY 1, 2) TO 'data/interim/customer_months.csv' WITH (FORMAT csv, HEADER)
\copy (SELECT invoice_month AS month, sum(amount) AS revenue FROM clean.revenue_lines WHERE customer_id IS NULL GROUP BY 1 ORDER BY 1) TO 'data/interim/unidentified_months.csv' WITH (FORMAT csv, HEADER)
\copy (SELECT * FROM clean.customers ORDER BY customer_id) TO 'data/interim/customers.csv' WITH (FORMAT csv, HEADER)
\copy (SELECT customer_id, invoice, min(invoice_time) AS ordered, sum(amount) AS order_value FROM clean.revenue_lines WHERE is_sale AND customer_id IS NOT NULL GROUP BY 1, 2 ORDER BY 1, 3) TO 'data/interim/orders.csv' WITH (FORMAT csv, HEADER)
