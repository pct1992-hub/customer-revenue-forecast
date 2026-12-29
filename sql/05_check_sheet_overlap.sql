-- Step 5. Trap 1: do the two sheets overlap?
-- Author: Peter Thompson
-- Compares the days that appear in both sheets, row by row. EXCEPT ALL returns rows in
-- one sheet with no partner in the other, so zero means the two copies are identical.

WITH first_sheet AS (
    SELECT "Invoice", "StockCode", "Description", "Quantity", "InvoiceDate", "Price", "Customer ID", "Country"
    FROM raw.sheet_2009_2010 WHERE "InvoiceDate" >= '2010-12-01'
), second_sheet AS (
    SELECT "Invoice", "StockCode", "Description", "Quantity", "InvoiceDate", "Price", "Customer ID", "Country"
    FROM raw.sheet_2010_2011 WHERE "InvoiceDate" < '2010-12-10'
)
SELECT 'Year 2009-2010' AS "Sheet", count(*) AS "Rows on December 1 to 9, 2010",
       round(sum("Quantity"::numeric * "Price"::numeric), 2) AS "Revenue",
       (SELECT count(*) FROM (TABLE first_sheet EXCEPT ALL TABLE second_sheet) x) AS "Rows Missing From the Other Sheet"
FROM first_sheet
UNION ALL
SELECT 'Year 2010-2011', count(*), round(sum("Quantity"::numeric * "Price"::numeric), 2),
       (SELECT count(*) FROM (TABLE second_sheet EXCEPT ALL TABLE first_sheet) x)
FROM second_sheet;
