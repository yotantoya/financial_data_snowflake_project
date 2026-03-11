-- =============================================================================
-- 02_eda / 03_eda_client_b_csv_json.sql
-- Purpose : EDA for Client B/C — CSV files and JSON transactions.
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;
USE SCHEMA   LANDING;
USE WAREHOUSE ANALYST_WH;

-- ============================================================
-- CUSTOMERS (CLIENT_C_CUSTOMERS)
-- ============================================================

-- [EDA-B-C-01] Row counts and duplicate check
SELECT
    COUNT(*)                              AS total_rows,
    COUNT(DISTINCT customer_id)           AS distinct_ids,
    COUNT(*) - COUNT(DISTINCT customer_id) AS duplicate_count
FROM CLIENT_C_CUSTOMERS;

-- [EDA-B-C-02] Duplicated customer_ids
SELECT customer_id, COUNT(*) AS occurrences
FROM   CLIENT_C_CUSTOMERS
GROUP  BY customer_id
HAVING occurrences > 1;
-- Expected: C-CUST-5001

-- [EDA-B-C-03] Null / empty critical fields
SELECT
    customer_id,
    IFF(NULLIF(TRIM(customer_name),'') IS NULL, 'MISSING', 'OK') AS name_status,
    IFF(NULLIF(TRIM(email),'')         IS NULL, 'MISSING', 'OK') AS email_status,
    IFF(NULLIF(TRIM(segment),'')       IS NULL, 'MISSING', 'OK') AS segment_status
FROM   CLIENT_C_CUSTOMERS
WHERE  NULLIF(TRIM(customer_name),'') IS NULL
    OR NULLIF(TRIM(email),'')         IS NULL
    OR NULLIF(TRIM(segment),'')       IS NULL;

-- [EDA-B-C-04] Invalid email format
SELECT customer_id, email
FROM   CLIENT_C_CUSTOMERS
WHERE  NULLIF(TRIM(email),'') IS NOT NULL
  AND  NOT REGEXP_LIKE(email, '^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$');
-- Expected: C-CUST-5006 (noemail@), C-CUST-5020 (jchen@@example..com)

-- [EDA-B-C-05] Segment distribution
SELECT COALESCE(NULLIF(TRIM(segment),''),'NULL') AS segment, COUNT(*) cnt
FROM   CLIENT_C_CUSTOMERS GROUP BY segment ORDER BY cnt DESC;

-- ============================================================
-- ORDERS (CLIENT_C_ORDERS)
-- ============================================================

-- [EDA-B-O-01] Duplicates
SELECT order_id, COUNT(*) AS occ FROM CLIENT_C_ORDERS GROUP BY order_id HAVING occ > 1;

-- [EDA-B-O-02] Missing order_date
SELECT order_id, customer_id, order_status
FROM   CLIENT_C_ORDERS WHERE NULLIF(TRIM(order_date),'') IS NULL;

-- [EDA-B-O-03] Orphan customer FK
SELECT o.order_id, o.customer_id
FROM   CLIENT_C_ORDERS o
LEFT   JOIN CLIENT_C_CUSTOMERS c USING (customer_id)
WHERE  c.customer_id IS NULL;
-- Expected: C-ORD-9008 → C-CUST-9999

-- [EDA-B-O-04] Order date range
SELECT MIN(TRY_TO_DATE(order_date)) AS min_date,
       MAX(TRY_TO_DATE(order_date)) AS max_date
FROM   CLIENT_C_ORDERS WHERE NULLIF(TRIM(order_date),'') IS NOT NULL;

-- ============================================================
-- PRODUCTS (CLIENT_C_PRODUCTS)
-- ============================================================

-- [EDA-B-P-01] Duplicate SKU
SELECT sku, COUNT(*) occ FROM CLIENT_C_PRODUCTS GROUP BY sku HAVING occ > 1;
-- Expected: C-SKU-003, C-SKU-011

-- [EDA-B-P-02] Negative or zero price
SELECT sku, product_name, unit_price
FROM   CLIENT_C_PRODUCTS
WHERE  TRY_TO_DECIMAL(unit_price, 10, 2) <= 0;
-- Expected: C-SKU-999 (0.00), C-SKU-011 (-59.99)

-- [EDA-B-P-03] Unknown/anomalous products
SELECT * FROM CLIENT_C_PRODUCTS
WHERE  UPPER(TRIM(product_name)) = 'UNKNOWN PRODUCT';

-- ============================================================
-- PAYMENTS (CLIENT_C_PAYMENTS)
-- ============================================================

-- [EDA-B-PAY-01] Duplicate payment_id
SELECT payment_id, COUNT(*) occ FROM CLIENT_C_PAYMENTS GROUP BY payment_id HAVING occ > 1;
-- Expected: PAY-C-0001

-- [EDA-B-PAY-02] Negative amounts with status breakdown
SELECT
    status,
    COUNT(*)                                           AS total,
    SUM(CASE WHEN TRY_TO_DECIMAL(amount,10,2) < 0 THEN 1 ELSE 0 END) AS negative_count,
    SUM(CASE WHEN TRY_TO_DECIMAL(amount,10,2) = 0 THEN 1 ELSE 0 END) AS zero_count
FROM   CLIENT_C_PAYMENTS
GROUP  BY status;
-- Finding: REFUNDED status should have negative amounts (valid refunds)
-- Finding: SETTLED with amount=0 is anomalous

-- [EDA-B-PAY-03] Negative amounts NOT paired with REFUNDED status (invalid)
SELECT payment_id, order_id, amount, status
FROM   CLIENT_C_PAYMENTS
WHERE  TRY_TO_DECIMAL(amount,10,2) < 0
  AND  UPPER(TRIM(status)) != 'REFUNDED';

-- [EDA-B-PAY-04] Orphan order FK (payment referencing non-existent order)
SELECT p.payment_id, p.order_id
FROM   CLIENT_C_PAYMENTS p
LEFT   JOIN CLIENT_C_ORDERS o USING (order_id)
WHERE  o.order_id IS NULL;

-- [EDA-B-PAY-05] Payment method distribution
SELECT payment_method, COUNT(*) cnt FROM CLIENT_C_PAYMENTS GROUP BY payment_method;

-- ============================================================
-- JSON TRANSACTIONS (CLIENT_C_TRANSACTIONS_JSON)
-- ============================================================

-- [EDA-B-J-01] How many transaction records are in the JSON?
SELECT COUNT(*) AS transaction_count
FROM   CLIENT_C_TRANSACTIONS_JSON x,
       LATERAL FLATTEN(input => x.raw_json:transactions) t;

-- [EDA-B-J-02] Inspect first transaction (structure check)
SELECT t.value AS sample_transaction
FROM   CLIENT_C_TRANSACTIONS_JSON x,
       LATERAL FLATTEN(input => x.raw_json:transactions) t
LIMIT  3;

-- [EDA-B-J-03] Extract flattened transaction fields
SELECT
    t.value:id::STRING                       AS transaction_id,
    t.value:order:id::STRING                 AS order_id,
    t.value:order:date::STRING               AS order_date,
    t.value:order:customer:id::STRING        AS customer_id,
    t.value:order:customer:name::STRING      AS customer_name,
    t.value:order:customer:email::STRING     AS customer_email,
    t.value:payment:method::STRING           AS payment_method,
    t.value:payment:total::DECIMAL(10,2)     AS payment_total,
    ARRAY_SIZE(t.value:items)                AS item_count
FROM   CLIENT_C_TRANSACTIONS_JSON x,
       LATERAL FLATTEN(input => x.raw_json:transactions) t
LIMIT  20;

-- [EDA-B-J-04] Duplicate transaction id
SELECT txn_id, COUNT(*) AS occ
FROM (
    SELECT t.value:id::STRING AS txn_id
    FROM   CLIENT_C_TRANSACTIONS_JSON x,
           LATERAL FLATTEN(input => x.raw_json:transactions) t
)
GROUP BY txn_id
HAVING occ > 1;
-- Expected: C-TXN-3001 (second copy has 0 items)

-- [EDA-B-J-05] Null order date
SELECT t.value:id::STRING AS txn_id, t.value:order:date AS order_date_raw
FROM   CLIENT_C_TRANSACTIONS_JSON x,
       LATERAL FLATTEN(input => x.raw_json:transactions) t
WHERE  t.value:order:date IS NULL;
-- Expected: C-TXN-3004

-- [EDA-B-J-06] Null order id
SELECT t.value:id::STRING AS txn_id, t.value:order:id AS order_id_raw
FROM   CLIENT_C_TRANSACTIONS_JSON x,
       LATERAL FLATTEN(input => x.raw_json:transactions) t
WHERE  t.value:order:id IS NULL;
-- Expected: C-TXN-3005

-- [EDA-B-J-07] Negative or zero item quantities
SELECT
    t.value:id::STRING  AS txn_id,
    i.value:sku::STRING AS sku,
    i.value:qty::INT    AS qty
FROM   CLIENT_C_TRANSACTIONS_JSON x,
       LATERAL FLATTEN(input => x.raw_json:transactions) t,
       LATERAL FLATTEN(input => t.value:items)           i
WHERE  i.value:qty::INT <= 0;
-- Expected: C-TXN-3003 (qty=-3), C-TXN-3007 (qty=0)

-- [EDA-B-J-08] Transactions with empty items array
SELECT t.value:id::STRING AS txn_id, ARRAY_SIZE(t.value:items) AS item_count
FROM   CLIENT_C_TRANSACTIONS_JSON x,
       LATERAL FLATTEN(input => x.raw_json:transactions) t
WHERE  ARRAY_SIZE(t.value:items) = 0;

-- [EDA-B-J-09] Invalid customer email in JSON transactions
SELECT
    t.value:id::STRING                   AS txn_id,
    t.value:order:customer:email::STRING AS email
FROM   CLIENT_C_TRANSACTIONS_JSON x,
       LATERAL FLATTEN(input => x.raw_json:transactions) t
WHERE  t.value:order:customer:email IS NOT NULL
  AND  NOT REGEXP_LIKE(t.value:order:customer:email::STRING,
            '^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$');
-- Expected: C-TXN-3006 (noemail@)

-- [EDA-B-J-10] Orphan customer (not in CLIENT_C_CUSTOMERS)
SELECT DISTINCT t.value:order:customer:id::STRING AS cust_id
FROM   CLIENT_C_TRANSACTIONS_JSON x,
       LATERAL FLATTEN(input => x.raw_json:transactions) t
WHERE  t.value:order:customer:id::STRING NOT IN (
    SELECT customer_id FROM CLIENT_C_CUSTOMERS WHERE customer_id IS NOT NULL
);
-- Expected: C-CUST-9999

-- [EDA-B-J-11] Extra / unexpected keys in transaction object
SELECT t.value:id::STRING AS txn_id,
       t.value:metadata   AS metadata_field,
       t.value:shipping   AS shipping_field,
       t.value:tags       AS tags_field
FROM   CLIENT_C_TRANSACTIONS_JSON x,
       LATERAL FLATTEN(input => x.raw_json:transactions) t
WHERE  t.value:metadata IS NOT NULL
    OR t.value:shipping IS NOT NULL
    OR t.value:tags IS NOT NULL;

-- [EDA-B-J-12] Zero-total payments in JSON
SELECT t.value:id::STRING              AS txn_id,
       t.value:payment:total::DECIMAL  AS total
FROM   CLIENT_C_TRANSACTIONS_JSON x,
       LATERAL FLATTEN(input => x.raw_json:transactions) t
WHERE  t.value:payment:total::DECIMAL = 0;

-- ============================================================
-- CROSS-CLIENT ANOMALY SUMMARY VIEW
-- ============================================================
-- Useful for management reporting on data quality across all sources

SELECT 'CLIENT_A' AS client, 'customer' AS entity,
       'duplicate_id'  AS anomaly_type, COUNT(*) AS count
FROM (
    SELECT customer_id, COUNT(*) c FROM LANDING.CLIENT_A_CUSTOMERS
    GROUP BY customer_id HAVING c > 1
)
UNION ALL
SELECT 'CLIENT_A', 'customer', 'invalid_email', COUNT(*)
FROM   LANDING.CLIENT_A_CUSTOMERS
WHERE  NULLIF(TRIM(email),'') IS NOT NULL
  AND  NOT REGEXP_LIKE(email, '^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$')
UNION ALL
SELECT 'CLIENT_A', 'order', 'missing_date', COUNT(*)
FROM   LANDING.CLIENT_A_ORDERS WHERE NULLIF(TRIM(order_date),'') IS NULL
UNION ALL
SELECT 'CLIENT_A', 'product', 'negative_price', COUNT(*)
FROM   LANDING.CLIENT_A_PRODUCTS WHERE TRY_TO_DECIMAL(unit_price,10,2) < 0
UNION ALL
SELECT 'CLIENT_B', 'customer', 'duplicate_id', COUNT(*)
FROM (
    SELECT customer_id, COUNT(*) c FROM LANDING.CLIENT_C_CUSTOMERS
    GROUP BY customer_id HAVING c > 1
)
UNION ALL
SELECT 'CLIENT_B', 'customer', 'invalid_email', COUNT(*)
FROM   LANDING.CLIENT_C_CUSTOMERS
WHERE  NULLIF(TRIM(email),'') IS NOT NULL
  AND  NOT REGEXP_LIKE(email, '^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$')
UNION ALL
SELECT 'CLIENT_B', 'payment', 'duplicate_id', COUNT(*)
FROM (
    SELECT payment_id, COUNT(*) c FROM LANDING.CLIENT_C_PAYMENTS
    GROUP BY payment_id HAVING c > 1
)
ORDER BY client, entity, anomaly_type;
