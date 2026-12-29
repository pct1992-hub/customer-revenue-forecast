-- Step 4. Check the load against the figures in the brief.
-- Author: Peter Thompson
-- The row count and dates come from UCI. The other figures came from other people's
-- projects, so this confirms them. "Exact duplicate rows" counts every row after the
-- first in a set that is identical in all eight published columns.

WITH both_sheets AS (
    SELECT 1 AS sheet, * FROM raw.sheet_2009_2010
    UNION ALL
    SELECT 2 AS sheet, * FROM raw.sheet_2010_2011
), sets AS (
    SELECT count(*) AS copies,
           count(*) FILTER (WHERE sheet = 1) AS in_first,
           count(*) FILTER (WHERE sheet = 2) AS in_second
    FROM both_sheets
    GROUP BY "Invoice", "StockCode", "Description", "Quantity", "InvoiceDate", "Price", "Customer ID", "Country"
), figures (n, item, brief, loaded) AS (
              SELECT 1, 'Rows in Both Sheets', '1067371', (SELECT count(*) FROM both_sheets)::text
    UNION ALL SELECT 2, 'First Invoice Date', '2009-12-01', (SELECT min("InvoiceDate"::timestamp)::date FROM both_sheets)::text
    UNION ALL SELECT 3, 'Last Invoice Date', '2011-12-09', (SELECT max("InvoiceDate"::timestamp)::date FROM both_sheets)::text
    UNION ALL SELECT 4, 'Rows With No Customer Number', '243007', (SELECT count(*) FROM both_sheets WHERE "Customer ID" IS NULL)::text
    UNION ALL SELECT 5, 'Exact Duplicate Rows', '34335', (SELECT sum(copies - 1) FROM sets)::text
    UNION ALL SELECT 6, 'Duplicates: Different Rows Found in Both Sheets', '22202', (SELECT count(*) FROM sets WHERE in_first > 0 AND in_second > 0)::text
    UNION ALL SELECT 7, 'Duplicates: Repeats Within the First Sheet', NULL, (SELECT sum(in_first - 1) FROM sets WHERE in_first > 0)::text
    UNION ALL SELECT 8, 'Duplicates: Repeats Within the Second Sheet', NULL, (SELECT sum(in_second - 1) FROM sets WHERE in_second > 0)::text
)
SELECT item AS "Item", brief AS "Brief", loaded AS "Loaded",
       CASE WHEN brief IS NULL THEN 'Not in Brief' WHEN brief = loaded THEN 'Yes' ELSE 'No' END AS "Matches"
FROM figures
ORDER BY n;
