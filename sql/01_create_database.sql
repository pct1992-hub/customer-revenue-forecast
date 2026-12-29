-- Step 1. Create the project database.
-- Author: Peter Thompson
-- Run once, while connected to the default "postgres" database. Every later file
-- runs inside customer_revenue.
-- If the database already exists, this stops with an error and changes nothing.

CREATE DATABASE customer_revenue;
