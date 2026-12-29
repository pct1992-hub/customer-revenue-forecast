-- Step 3. Load both sheets.
-- Author: Peter Thompson
-- Run code/prepare_load_files.R first. It turns the Excel sheets into two CSV files.
-- Then run this in pgAdmin's PSQL Tool, connected to customer_revenue, from the
-- project folder. (\copy is a psql command, so it does not run in the Query Tool.)
-- HEADER match makes PostgreSQL stop if the file's column names or order differ from
-- the table's. Both files load together or not at all.

\set ON_ERROR_STOP on
BEGIN;
-- Stop if the tables already hold data, so the files can never be loaded twice.
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM raw.sheet_2009_2010) OR EXISTS (SELECT 1 FROM raw.sheet_2010_2011) THEN
        RAISE EXCEPTION 'The raw tables already hold data. Nothing was loaded.';
    END IF;
END $$;

\copy raw.sheet_2009_2010 FROM 'data/raw/sheet_2009_2010.csv' WITH (FORMAT csv, HEADER match, ENCODING 'UTF8')
\copy raw.sheet_2010_2011 FROM 'data/raw/sheet_2010_2011.csv' WITH (FORMAT csv, HEADER match, ENCODING 'UTF8')
COMMIT;

SELECT 'Year 2009-2010' AS sheet, count(*) AS rows_loaded FROM raw.sheet_2009_2010
UNION ALL
SELECT 'Year 2010-2011', count(*) FROM raw.sheet_2010_2011;
