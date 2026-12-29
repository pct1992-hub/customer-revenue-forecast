-- Step 17. New finding: do lines with no customer number pay a different price?
-- Author: Peter Thompson
-- Compares the middle price of the same product in the same month, with and without a
-- customer number.

WITH prices AS (
    SELECT stock_code, invoice_month,
           percentile_cont(0.5) WITHIN GROUP (ORDER BY price) FILTER (WHERE customer_id IS NOT NULL) AS known_price,
           percentile_cont(0.5) WITHIN GROUP (ORDER BY price) FILTER (WHERE customer_id IS NULL)     AS unknown_price
    FROM clean.revenue_lines WHERE is_sale
    GROUP BY stock_code, invoice_month
), compared AS (
    SELECT l.*, p.unknown_price / p.known_price AS ratio, p.known_price, p.unknown_price,
           CASE WHEN l.invoice_time < '2011-01-01' THEN 'Through December 2010' ELSE 'From January 2011' END AS period
    FROM clean.revenue_lines l JOIN prices p USING (stock_code, invoice_month)
    WHERE l.is_sale AND p.known_price > 0 AND p.unknown_price > 0
), pairs AS (
    SELECT DISTINCT period, stock_code, invoice_month, ratio FROM compared
)
SELECT c.period AS "Period",
       (SELECT count(*) FROM pairs p WHERE p.period = c.period) AS "Product-Months Compared",
       (SELECT round(percentile_cont(0.5) WITHIN GROUP (ORDER BY ratio)::numeric, 3) FROM pairs p WHERE p.period = c.period) AS "Middle Price Ratio (No Customer / Customer)",
       round(100 * avg((price >= 1.5 * known_price)::int) FILTER (WHERE customer_id IS NULL), 1)     AS "% of No-Customer Lines at 1.5x the Known Price or More",
       round(100 * avg((price >= 1.5 * known_price)::int) FILTER (WHERE customer_id IS NOT NULL), 1) AS "% of Known-Customer Lines at 1.5x the Known Price or More"
FROM compared c
GROUP BY c.period
ORDER BY c.period DESC;
