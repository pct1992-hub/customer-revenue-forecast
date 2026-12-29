-- Step 2. Create one table per Excel sheet for the original data.
-- Author: Peter Thompson
-- Run inside customer_revenue.
-- Every published column is text and keeps the name used in the workbook, so nothing
-- is changed or lost on the way in. Types and names are fixed later, in a view.
-- sheet_row is the row's position in the Excel sheet, because the data has no line ID.
-- There is no DROP here on purpose. If the tables exist, this stops with an error.

CREATE SCHEMA raw;
CREATE SCHEMA clean;

CREATE TABLE raw.sheet_2009_2010 (
    sheet_row     integer PRIMARY KEY,
    "Invoice"     text,
    "StockCode"   text,
    "Description" text,
    "Quantity"    text,
    "InvoiceDate" text,
    "Price"       text,
    "Customer ID" text,
    "Country"     text
);

-- The two sheets share the same columns.
CREATE TABLE raw.sheet_2010_2011 (LIKE raw.sheet_2009_2010 INCLUDING ALL);

COMMENT ON TABLE raw.sheet_2009_2010 IS 'Sheet "Year 2009-2010", exactly as published. Chen (2012), Online Retail II, CC BY 4.0.';
COMMENT ON TABLE raw.sheet_2010_2011 IS 'Sheet "Year 2010-2011", exactly as published. Chen (2012), Online Retail II, CC BY 4.0.';

SELECT table_schema, table_name, count(*) AS columns
FROM information_schema.columns
WHERE table_schema = 'raw'
GROUP BY 1, 2
ORDER BY 2;
