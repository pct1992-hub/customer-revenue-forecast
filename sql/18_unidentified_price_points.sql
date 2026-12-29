-- Step 18. New finding, continued: the most common prices with no customer number.
-- Author: Peter Thompson
-- UK sales tax (VAT) rose from 17.5% to 20% on January 4, 2011. If these are shop prices
-- with the tax taken off, adding the tax back should give ordinary prices such as 2.95.

WITH lines AS (
    SELECT price, CASE WHEN invoice_time < '2011-01-04' THEN 1 ELSE 2 END AS period,
           CASE WHEN invoice_time < '2011-01-04' THEN 1.175 ELSE 1.20 END AS vat
    FROM clean.revenue_lines
    WHERE customer_id IS NULL AND is_sale
), counted AS (
    SELECT period, vat, price, count(*) AS lines,
           round(100.0 * count(*) / sum(count(*)) OVER (PARTITION BY period), 1) AS pct,
           row_number() OVER (PARTITION BY period ORDER BY count(*) DESC) AS place
    FROM lines GROUP BY period, vat, price
)
SELECT place AS "Rank",
       max(price) FILTER (WHERE period = 1) AS "Price Before January 4, 2011",
       round(max(price * vat) FILTER (WHERE period = 1), 2) AS "With 17.5% VAT",
       max(pct) FILTER (WHERE period = 1) AS "% of Lines Before",
       max(price) FILTER (WHERE period = 2) AS "Price From January 4, 2011",
       round(max(price * vat) FILTER (WHERE period = 2), 2) AS "With 20% VAT",
       max(pct) FILTER (WHERE period = 2) AS "% of Lines After"
FROM counted
WHERE place <= 12
GROUP BY place
ORDER BY place;
