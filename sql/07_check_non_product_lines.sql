-- Step 7. Trap 4: which lines are not products?
-- Author: Peter Thompson
-- Counts exclude the overlap. The total row should equal every line in the data.

SELECT coalesce(line_type, 'All Lines')                                    AS "Line Type",
       count(*)                                                           AS "Rows",
       round(sum(amount), 2)                                              AS "Net Amount",
       round(sum(amount) FILTER (WHERE amount > 0), 2)                    AS "Positive Lines",
       round(sum(amount) FILTER (WHERE amount < 0), 2)                    AS "Negative Lines",
       count(*) FILTER (WHERE customer_id IS NULL)                        AS "Rows With No Customer",
       string_agg(DISTINCT stock_code, ', ') FILTER (WHERE line_type <> 'Product' AND stock_code NOT LIKE 'GIFT%') AS "Stock Codes"
FROM clean.order_lines
WHERE NOT is_overlap
GROUP BY ROLLUP (line_type)
ORDER BY line_type IS NULL, abs(sum(amount)) DESC;
