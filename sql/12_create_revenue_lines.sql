-- Step 12. Apply the cleaning steps, and record what each one removes.
-- Author: Peter Thompson
-- Revenue is product sales, net of cancellations and discounts (decision 1). Postage,
-- fees, and adjustments are left out.
-- Each row is removed by the first step that applies to it, so nothing counts twice.
-- Lines with no customer number stay in, and repeated lines stay in (see step 11).

DROP VIEW IF EXISTS clean.revenue_lines;
DROP TABLE IF EXISTS clean.cleaning_steps;
DROP MATERIALIZED VIEW IF EXISTS clean.labeled_lines;

CREATE MATERIALIZED VIEW clean.labeled_lines AS
SELECT l.*,
       CASE
           WHEN is_overlap                          THEN 1
           WHEN invoice_time >= '2011-12-01'        THEN 2
           WHEN price = 0                           THEN 3
           WHEN line_type = 'Postage and Packing'   THEN 4
           WHEN line_type IN ('Amazon Fee', 'Bank Charge', 'Charity Commission') THEN 5
           WHEN line_type = 'Bad Debt'              THEN 6
           WHEN line_type IN ('Manual Adjustment', 'Account Adjustment') THEN 7
           WHEN line_type IN ('Samples', 'Gift Voucher', 'Test Product') THEN 8
           WHEN r.line_id IS NOT NULL               THEN 9
       END AS removed_at_step
FROM clean.order_lines l
LEFT JOIN (
    -- Only pairs where both lines fall before the cutoff date.
    SELECT unnest(ARRAY[p.order_line_id, p.cancel_line_id]) AS line_id
    FROM clean.reversed_pairs p
    WHERE p.canceled < '2011-12-01'
) r USING (line_id);

CREATE UNIQUE INDEX ON clean.labeled_lines (line_id);
ANALYZE clean.labeled_lines;

-- The lines that count as revenue. Year 1 is December 2009 to November 2010, and
-- year 2 is December 2010 to November 2011.
CREATE VIEW clean.revenue_lines AS
SELECT line_id, invoice, stock_code, description, quantity, invoice_time, invoice_month, price, amount,
       customer_id, country, line_type, repeat_number,
       line_type = 'Product' AND NOT is_cancellation AS is_sale,   -- false for cancellations and discounts
       CASE WHEN invoice_time < '2010-12-01' THEN 1 ELSE 2 END AS plan_year
FROM clean.labeled_lines
WHERE removed_at_step IS NULL;

CREATE TABLE clean.cleaning_steps AS
WITH names (step, step_name) AS (
    VALUES (0, 'All Rows as Loaded'),
           (1, 'Overlap: Second Copy of December 1 to 9, 2010'),
           (2, 'Partial Month: December 1 to 9, 2011'),
           (3, 'Zero-Price Lines (Stock Notes and Free Items)'),
           (4, 'Postage, Carriage, and Packing'),
           (5, 'Amazon Fees, Bank Charges, and Charity Commission'),
           (6, 'Bad Debt Entries'),
           (7, 'Manual and Account Adjustments'),
           (8, 'Samples, Gift Vouchers, and Test Products'),
           (9, 'Orders Reversed Within One Day (Both Lines)')
), removed AS (
    SELECT n.step, n.step_name, count(l.line_id) AS rows_removed, coalesce(sum(l.amount), 0) AS revenue_removed
    FROM names n LEFT JOIN clean.labeled_lines l ON l.removed_at_step = n.step
    GROUP BY n.step, n.step_name
), totals AS (
    SELECT count(*) AS all_rows, sum(amount) AS all_revenue FROM clean.labeled_lines
)
SELECT step, step_name, rows_removed, round(revenue_removed, 2) AS revenue_removed,
       all_rows - sum(rows_removed) OVER (ORDER BY step) AS rows_left,
       round(all_revenue - sum(revenue_removed) OVER (ORDER BY step), 2) AS revenue_left
FROM removed CROSS JOIN totals;

SELECT step AS "Step", step_name AS "Step Name", rows_removed AS "Rows Removed", revenue_removed AS "Revenue Removed",
       rows_left AS "Rows Left", revenue_left AS "Revenue Left"
FROM clean.cleaning_steps
UNION ALL
SELECT 10, 'Check: Rows in clean.revenue_lines', NULL, NULL, count(*), round(sum(amount), 2) FROM clean.revenue_lines
ORDER BY 1;
