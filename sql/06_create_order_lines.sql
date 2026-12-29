-- Step 6. Build one readable, correctly typed set of order lines.
-- Author: Peter Thompson
-- Every original row is still here. Nothing is removed; rows are only labeled:
--   is_overlap       the first sheet's copy of December 1 to 9, 2010 (trap 1)
--   is_cancellation  invoice number starts with C (trap 3)
--   line_type        product, or the kind of non-product line (trap 4)
--   repeat_number    1 for the first of a set of identical rows in a sheet, then 2, 3...
-- Stock codes are put in capitals, because 85123a and 85123A are the same product.
-- This is a saved result built from the raw tables, so it can be rebuilt at any time.
-- The DROP lines below remove only saved results made by steps 6, 10, 12, 22, and 23. The
-- original data in the raw schema is never touched.

DROP TABLE IF EXISTS clean.cohorts;
DROP TABLE IF EXISTS clean.customers;
DROP VIEW IF EXISTS clean.revenue_lines;
DROP TABLE IF EXISTS clean.cleaning_steps;
DROP MATERIALIZED VIEW IF EXISTS clean.labeled_lines;
DROP MATERIALIZED VIEW IF EXISTS clean.reversed_pairs;
DROP MATERIALIZED VIEW IF EXISTS clean.order_lines;

CREATE MATERIALIZED VIEW clean.order_lines AS
WITH both_sheets AS (
    SELECT 1 AS sheet, * FROM raw.sheet_2009_2010
    UNION ALL
    SELECT 2 AS sheet, * FROM raw.sheet_2010_2011
), typed AS (
    SELECT row_number() OVER (ORDER BY sheet, sheet_row)      AS line_id,
           sheet, sheet_row,
           "Invoice"                                         AS invoice,
           upper(trim("StockCode"))                          AS stock_code,
           nullif(trim("Description"), '')                   AS description,
           "Quantity"::int                                   AS quantity,
           "InvoiceDate"::timestamp                          AS invoice_time,
           date_trunc('month', "InvoiceDate"::timestamp)::date AS invoice_month,
           "Price"::numeric                                  AS price,
           "Customer ID"::int                                AS customer_id,
           "Country"                                         AS country,
           "Quantity"::int * "Price"::numeric                AS amount,
           "Invoice" LIKE 'C%'                               AS is_cancellation,
           sheet = 1 AND "InvoiceDate" >= '2010-12-01'       AS is_overlap,
           row_number() OVER (PARTITION BY sheet, "Invoice", "StockCode", "Description", "Quantity",
                                           "InvoiceDate", "Price", "Customer ID", "Country"
                              ORDER BY sheet_row)            AS repeat_number
    FROM both_sheets
)
SELECT *,
       CASE
           WHEN stock_code IN ('POST', 'DOT', 'C2', 'C3', '23444', '23574') THEN 'Postage and Packing'
           WHEN stock_code = 'M'                                  THEN 'Manual Adjustment'
           WHEN stock_code IN ('ADJUST', 'ADJUST2')               THEN 'Account Adjustment'
           WHEN stock_code = 'B'                                  THEN 'Bad Debt'
           WHEN stock_code = 'AMAZONFEE'                          THEN 'Amazon Fee'
           WHEN stock_code = 'BANK CHARGES'                       THEN 'Bank Charge'
           WHEN stock_code = 'CRUK'                               THEN 'Charity Commission'
           WHEN stock_code = 'D'                                  THEN 'Discount'
           WHEN stock_code = 'S'                                  THEN 'Samples'
           WHEN stock_code LIKE 'GIFT%' OR stock_code = '22016'   THEN 'Gift Voucher'
           WHEN stock_code LIKE 'TEST%'                           THEN 'Test Product'
           ELSE 'Product'
       END AS line_type
FROM typed;

CREATE UNIQUE INDEX ON clean.order_lines (line_id);
CREATE INDEX ON clean.order_lines (customer_id, stock_code, price);
ANALYZE clean.order_lines;

SELECT count(*) AS "Rows", round(sum(amount), 2) AS "Revenue" FROM clean.order_lines;
