-- =============================================================================
-- 02_eda / 01_eda_client_a_csv.sql
-- Purpose : Exploratory Data Analysis against LANDING tables for Client A CSV.
--           Run interactively after ingestion. Results are documented in
--           docs/eda_findings.md. This file is NOT part of the automated pipeline.
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;
USE SCHEMA   LANDING;
USE WAREHOUSE ANALYST_WH;

-- ============================================================
-- CUSTOMERS
-- ============================================================

-- [EDA-A-C-01] Total rows vs distinct customer_id → detect duplicates
SELECT
    COUNT(*)                              AS total_rows,
    COUNT(DISTINCT customer_id)           AS distinct_ids,
    COUNT(*) - COUNT(DISTINCT customer_id) AS duplicate_row_count
FROM CLIENT_A_CUSTOMERS;
-- Expected: total=23, distinct=22, duplicates=1 (CUST-A-0001)

-- [EDA-A-C-02] Which customer_ids are duplicated?
SELECT customer_id, COUNT(*) AS occurrences
FROM   CLIENT_A_CUSTOMERS
GROUP  BY customer_id
HAVING occurrences > 1
ORDER  BY occurrences DESC;

-- [EDA-A-C-03] Null / empty critical fields audit
SELECT
    customer_id,
    IFF(NULLIF(TRIM(first_name),  '') IS NULL, 'MISSING', 'OK') AS first_name_status,
    IFF(NULLIF(TRIM(last_name),   '') IS NULL, 'MISSING', 'OK') AS last_name_status,
    IFF(NULLIF(TRIM(email),       '') IS NULL, 'MISSING', 'OK') AS email_status,
    IFF(NULLIF(TRIM(loyalty_tier),'') IS NULL, 'MISSING', 'OK') AS tier_status,
    IFF(NULLIF(TRIM(is_active),   '') IS NULL, 'MISSING', 'OK') AS active_status
FROM CLIENT_A_CUSTOMERS
WHERE
    NULLIF(TRIM(first_name),  '') IS NULL OR
    NULLIF(TRIM(last_name),   '') IS NULL OR
    NULLIF(TRIM(email),       '') IS NULL OR
    NULLIF(TRIM(loyalty_tier),'') IS NULL OR
    NULLIF(TRIM(is_active),   '') IS NULL;

-- [EDA-A-C-04] Invalid email format
SELECT customer_id, email
FROM   CLIENT_A_CUSTOMERS
WHERE  NULLIF(TRIM(email), '') IS NOT NULL
  AND  NOT REGEXP_LIKE(email, '^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$');

-- [EDA-A-C-05] Loyalty tier value distribution (includes NULLs)
SELECT
    COALESCE(NULLIF(TRIM(loyalty_tier),''), 'NULL/EMPTY') AS tier,
    COUNT(*) AS cnt
FROM   CLIENT_A_CUSTOMERS
GROUP  BY tier
ORDER  BY cnt DESC;

-- [EDA-A-C-06] Completely null/empty rows (ghost rows)
SELECT *
FROM   CLIENT_A_CUSTOMERS
WHERE  NULLIF(TRIM(COALESCE(customer_id,'')),'') IS NULL
   AND NULLIF(TRIM(COALESCE(email,'')),'') IS NULL
   AND NULLIF(TRIM(COALESCE(first_name,'')),'') IS NULL;

-- ============================================================
-- ORDERS
-- ============================================================

-- [EDA-A-O-01] Duplicate order_id
SELECT order_id, COUNT(*) AS occurrences
FROM   CLIENT_A_ORDERS
GROUP  BY order_id
HAVING occurrences > 1;

-- [EDA-A-O-02] Missing order_date
SELECT order_id, customer_id, order_status
FROM   CLIENT_A_ORDERS
WHERE  NULLIF(TRIM(order_date), '') IS NULL;

-- [EDA-A-O-03] Orphan customer_id (customer not in CLIENT_A_CUSTOMERS)
SELECT o.order_id, o.customer_id
FROM   CLIENT_A_ORDERS o
LEFT   JOIN CLIENT_A_CUSTOMERS c USING (customer_id)
WHERE  c.customer_id IS NULL;

-- [EDA-A-O-04] Order status distribution
SELECT order_status, COUNT(*) cnt
FROM   CLIENT_A_ORDERS
GROUP  BY order_status;

-- [EDA-A-O-05] Date range of orders (sanity check)
SELECT
    MIN(TRY_TO_DATE(order_date)) AS earliest_date,
    MAX(TRY_TO_DATE(order_date)) AS latest_date,
    COUNT(*)                      AS total_orders,
    COUNT(DISTINCT customer_id)   AS unique_customers
FROM   CLIENT_A_ORDERS
WHERE  NULLIF(TRIM(order_date), '') IS NOT NULL;

-- ============================================================
-- PRODUCTS
-- ============================================================

-- [EDA-A-P-01] Duplicate SKU
SELECT sku, COUNT(*) AS occurrences
FROM   CLIENT_A_PRODUCTS
GROUP  BY sku
HAVING occurrences > 1;

-- [EDA-A-P-02] Negative or zero price
SELECT sku, product_name, unit_price
FROM   CLIENT_A_PRODUCTS
WHERE  TRY_TO_DECIMAL(unit_price, 10, 2) <= 0;

-- [EDA-A-P-03] Unknown / anomalous products
SELECT *
FROM   CLIENT_A_PRODUCTS
WHERE  UPPER(TRIM(category))      = 'UNKNOWN'
    OR UPPER(TRIM(product_name))  = 'UNKNOWN PRODUCT';

-- [EDA-A-P-04] Category distribution
SELECT category, COUNT(*) cnt
FROM   CLIENT_A_PRODUCTS
GROUP  BY category
ORDER  BY cnt DESC;

-- [EDA-A-P-05] Price range analysis
SELECT
    MIN(TRY_TO_DECIMAL(unit_price,10,2)) AS min_price,
    MAX(TRY_TO_DECIMAL(unit_price,10,2)) AS max_price,
    AVG(TRY_TO_DECIMAL(unit_price,10,2)) AS avg_price,
    PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY TRY_TO_DECIMAL(unit_price,10,2)) AS median_price
FROM   CLIENT_A_PRODUCTS
WHERE  TRY_TO_DECIMAL(unit_price,10,2) IS NOT NULL;
