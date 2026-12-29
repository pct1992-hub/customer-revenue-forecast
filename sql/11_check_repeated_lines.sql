-- Step 11. New finding: identical lines repeated inside one sheet.
-- Author: Peter Thompson
-- The data has no line number, so a repeated line could be a copying mistake or the
-- same product entered twice on one order. This compares repeats that are identical
-- with repeats of the same product that differ in quantity or price.

WITH sales AS (
    SELECT * FROM clean.order_lines
    WHERE NOT is_overlap AND NOT is_cancellation AND price > 0 AND line_type = 'Product'
), positions AS (
    SELECT *, sheet_row - lag(sheet_row) OVER (PARTITION BY invoice, stock_code, description, quantity, invoice_time, price, customer_id, country
                                               ORDER BY sheet_row) AS rows_apart
    FROM sales
), per_product AS (
    SELECT invoice, stock_code, count(*) AS lines, count(*) FILTER (WHERE repeat_number > 1) AS identical
    FROM sales GROUP BY invoice, stock_code
)
SELECT 'Identical Repeats, All Lines (Rows)' AS "Measure", count(*)::numeric AS "Value" FROM clean.order_lines WHERE NOT is_overlap AND repeat_number > 1
UNION ALL SELECT 'Identical Repeats, All Lines (Revenue)', round(sum(amount), 2) FROM clean.order_lines WHERE NOT is_overlap AND repeat_number > 1
UNION ALL SELECT 'Product on an Order More Than Once', count(*) FROM per_product WHERE lines > 1
UNION ALL SELECT 'Of These, Every Repeat Is Identical', count(*) FROM per_product WHERE lines > 1 AND identical = lines - 1
UNION ALL SELECT 'Of These, Quantity or Price Differs', count(*) FROM per_product WHERE lines > 1 AND identical < lines - 1
UNION ALL SELECT 'Percent of Identical Repeats Directly Below the First', round(100.0 * avg((rows_apart = 1)::int), 1) FROM positions WHERE rows_apart IS NOT NULL
UNION ALL SELECT 'Middle Distance Between Identical Lines (Rows)', percentile_cont(0.5) WITHIN GROUP (ORDER BY rows_apart)::numeric FROM positions WHERE rows_apart IS NOT NULL;
