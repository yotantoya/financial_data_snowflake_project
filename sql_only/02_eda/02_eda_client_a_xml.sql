-- =============================================================================
-- 02_eda / 02_eda_client_a_xml.sql
-- Purpose : EDA for Client A XML transactions stored as VARIANT in LANDING.
--           All queries use XMLGET() + LATERAL FLATTEN to navigate XML structure.
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;
USE SCHEMA   LANDING;
USE WAREHOUSE ANALYST_WH;

-- ============================================================
-- FLATTEN helper CTE (reused in multiple queries)
-- We first flatten each <Transaction> element from the VARIANT
-- ============================================================

-- [EDA-A-X-01] Total transaction elements across all loaded XML files
SELECT COUNT(*) AS total_transaction_elements
FROM   CLIENT_A_TRANSACTIONS_XML x,
       LATERAL FLATTEN(input => x.raw_xml:"$") t
WHERE  t.key = 'Transaction';
-- Note: structure depends on how Snowflake parses XML to VARIANT.
-- If STRIP_OUTER_ELEMENT=TRUE, each file row IS already one Transaction.
-- Adjust path accordingly after inspecting: SELECT raw_xml FROM CLIENT_A_TRANSACTIONS_XML LIMIT 1;

-- Alternative path if one row = one SalesData document:
-- LATERAL FLATTEN(input => x.raw_xml:"SalesData"."Transaction")

-- [EDA-A-X-02] Inspect the raw VARIANT structure (first row)
SELECT raw_xml
FROM   CLIENT_A_TRANSACTIONS_XML
LIMIT  1;

-- [EDA-A-X-03] Extract key fields from transactions (path: SalesData.Transaction)
-- Adjust XML path based on actual VARIANT output from EDA-A-X-02
WITH txn AS (
    SELECT
        XMLGET(t.value, 'TransactionID'):"$"::STRING                       AS transaction_id,
        XMLGET(t.value:"Order",    'OrderID'):"$"::STRING                  AS order_id,
        XMLGET(t.value:"Order",    'OrderDate'):"$"::STRING                AS order_date,
        XMLGET(t.value:"Order"."Customer", 'CustomerID'):"$"::STRING       AS customer_id,
        XMLGET(t.value:"Order"."Customer"."Name", 'FirstName'):"$"::STRING AS first_name,
        XMLGET(t.value:"Order"."Customer"."Name", 'LastName'):"$"::STRING  AS last_name,
        XMLGET(t.value:"Order"."Customer", 'Email'):"$"::STRING            AS email,
        XMLGET(t.value:"Payment",  'Method'):"$"::STRING                   AS payment_method,
        TRY_TO_DECIMAL(XMLGET(t.value:"Payment", 'Amount'):"$"::STRING, 10, 2) AS payment_amount,
        x._source_file
    FROM CLIENT_A_TRANSACTIONS_XML x,
         LATERAL FLATTEN(input => x.raw_xml:"SalesData"."Transaction") t
)
SELECT * FROM txn LIMIT 20;

-- [EDA-A-X-04] Duplicate TransactionID
WITH txn_ids AS (
    SELECT XMLGET(t.value, 'TransactionID'):"$"::STRING AS transaction_id
    FROM   CLIENT_A_TRANSACTIONS_XML x,
           LATERAL FLATTEN(input => x.raw_xml:"SalesData"."Transaction") t
)
SELECT transaction_id, COUNT(*) AS occurrences
FROM   txn_ids
GROUP  BY transaction_id
HAVING occurrences > 1
ORDER  BY occurrences DESC;
-- Expected: TXN-1001 appears 2 times

-- [EDA-A-X-05] Empty / NULL TransactionID (un-keyed records)
SELECT
    t.value AS raw_transaction
FROM   CLIENT_A_TRANSACTIONS_XML x,
       LATERAL FLATTEN(input => x.raw_xml:"SalesData"."Transaction") t
WHERE  NULLIF(TRIM(XMLGET(t.value, 'TransactionID'):"$"::STRING), '') IS NULL;

-- [EDA-A-X-06] Negative item quantities per transaction
WITH items AS (
    SELECT
        XMLGET(t.value, 'TransactionID'):"$"::STRING    AS transaction_id,
        XMLGET(i.value, 'SKU'):"$"::STRING              AS sku,
        TRY_TO_NUMBER(XMLGET(i.value, 'Quantity'):"$"::STRING) AS quantity
    FROM   CLIENT_A_TRANSACTIONS_XML x,
           LATERAL FLATTEN(input => x.raw_xml:"SalesData"."Transaction") t,
           LATERAL FLATTEN(input => t.value:"Items"."Item")               i
)
SELECT * FROM items WHERE quantity < 0 ORDER BY transaction_id;

-- [EDA-A-X-07] Negative payment amounts
WITH payments AS (
    SELECT
        XMLGET(t.value, 'TransactionID'):"$"::STRING               AS transaction_id,
        XMLGET(t.value:"Payment", 'Method'):"$"::STRING            AS payment_method,
        TRY_TO_DECIMAL(XMLGET(t.value:"Payment", 'Amount'):"$"::STRING, 10, 2) AS payment_amount
    FROM   CLIENT_A_TRANSACTIONS_XML x,
           LATERAL FLATTEN(input => x.raw_xml:"SalesData"."Transaction") t
)
SELECT * FROM payments WHERE payment_amount < 0;
-- Expected: TXN-1005 (-89.99), TXN-1017 (-49.99)

-- [EDA-A-X-08] Missing or empty SKU in line items
WITH items AS (
    SELECT
        XMLGET(t.value, 'TransactionID'):"$"::STRING  AS transaction_id,
        XMLGET(i.value, 'SKU'):"$"::STRING            AS sku,
        XMLGET(i.value, 'Description'):"$"::STRING    AS description
    FROM   CLIENT_A_TRANSACTIONS_XML x,
           LATERAL FLATTEN(input => x.raw_xml:"SalesData"."Transaction") t,
           LATERAL FLATTEN(input => t.value:"Items"."Item")               i
)
SELECT * FROM items WHERE NULLIF(TRIM(sku), '') IS NULL;

-- [EDA-A-X-09] Schema drift detection — non-standard field names under Customer/Name
-- Detects the <LastLastName> anomaly in the duplicate TXN-1001
SELECT
    XMLGET(t.value, 'TransactionID'):"$"::STRING          AS transaction_id,
    XMLGET(t.value:"Order"."Customer"."Name", 'LastName'):"$"::STRING     AS standard_last_name,
    XMLGET(t.value:"Order"."Customer"."Name", 'LastLastName'):"$"::STRING AS drifted_last_name
FROM   CLIENT_A_TRANSACTIONS_XML x,
       LATERAL FLATTEN(input => x.raw_xml:"SalesData"."Transaction") t
WHERE  XMLGET(t.value:"Order"."Customer"."Name", 'LastLastName') IS NOT NULL;

-- [EDA-A-X-10] Extra / unexpected nested elements (Metadata, Tags, Preferences, Fees, Notes)
SELECT
    XMLGET(t.value, 'TransactionID'):"$"::STRING AS transaction_id,
    CASE WHEN t.value:"Order"."Customer"."Metadata"   IS NOT NULL THEN 'Y' ELSE 'N' END AS has_metadata,
    CASE WHEN t.value:"Order"."Customer"."Tags"        IS NOT NULL THEN 'Y' ELSE 'N' END AS has_tags,
    CASE WHEN t.value:"Order"."Customer"."Preferences" IS NOT NULL THEN 'Y' ELSE 'N' END AS has_preferences,
    CASE WHEN t.value:"Order"."Customer"."Notes"       IS NOT NULL THEN 'Y' ELSE 'N' END AS has_notes,
    CASE WHEN t.value:"Payment"."Fees"                 IS NOT NULL THEN 'Y' ELSE 'N' END AS has_fees
FROM   CLIENT_A_TRANSACTIONS_XML x,
       LATERAL FLATTEN(input => x.raw_xml:"SalesData"."Transaction") t
HAVING has_metadata='Y' OR has_tags='Y' OR has_preferences='Y'
    OR has_notes='Y' OR has_fees='Y';

-- [EDA-A-X-11] Payment method distribution
SELECT
    XMLGET(t.value:"Payment", 'Method'):"$"::STRING AS payment_method,
    COUNT(*) AS cnt
FROM   CLIENT_A_TRANSACTIONS_XML x,
       LATERAL FLATTEN(input => x.raw_xml:"SalesData"."Transaction") t
GROUP  BY payment_method;

-- [EDA-A-X-12] Transactions with zero payment amount (suspect records)
WITH payments AS (
    SELECT
        XMLGET(t.value, 'TransactionID'):"$"::STRING AS transaction_id,
        TRY_TO_DECIMAL(XMLGET(t.value:"Payment", 'Amount'):"$"::STRING, 10, 2) AS payment_amount
    FROM   CLIENT_A_TRANSACTIONS_XML x,
           LATERAL FLATTEN(input => x.raw_xml:"SalesData"."Transaction") t
)
SELECT * FROM payments WHERE payment_amount = 0 OR payment_amount IS NULL;

-- [EDA-A-X-13] Transaction count per source file
SELECT _source_file, COUNT(*) AS file_rows
FROM   CLIENT_A_TRANSACTIONS_XML
GROUP  BY _source_file
ORDER  BY _source_file;
