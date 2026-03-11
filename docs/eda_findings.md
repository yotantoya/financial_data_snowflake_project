# Exploratory Data Analysis — Financial Transaction Data

> **Role assumption:** Staff data engineer with 10+ years experience, 5+ in data platform engineering.  
> **Scope:** Pre-ingestion EDA performed against raw file contents. All findings are supported by SQL statements that would be executed *after* landing the raw data in Snowflake's `LANDING` schema (see `../sql_only/02_eda/`).  
> **Why EDA before modelling?** In a production ELT pipeline the files are ingested first into raw/landing tables (schema-on-read), then EDA runs against those tables to catalogue anomalies before any transformation is written. This document follows that order.

---

## 1. Data Sources Overview

| Source | Client | Formats | Tables / Files |
|--------|--------|---------|---------------|
| Client A | ClientA | CSV + XML | `Customer.csv`, `Orders.csv`, `Products.csv`, `ClientA_Transactions_1..7.xml` |
| Client B / C | ClientC | CSV + JSON | `Customer.CSV`, `Order.csv`, `Product.csv`, `Payments.csv`, `transactions.json` |

> **Note on naming:** The `Client B/` folder contains data labelled `clientC` in file headers — this is itself an anomaly (mismatched client label). We treat the folder as a logical "Client B" container but track the source label discrepancy in the DQ layer.

---

## 2. EDA Approach & Rationale

The EDA is structured around five failure categories derived from the project brief and universally present in financial data:

| Category | Risk | Why it matters |
|----------|------|----------------|
| **Duplicates** | Double-counting revenue | Financial regulators (IFRS 15, PCI-DSS) require deduplication |
| **Nulls / Missing keys** | Broken FK joins, unattributable revenue | Can't dimension a fact without a valid key |
| **Invalid formats** (email, date) | Bad segmentation, failed notifications | Downstream CRM/marketing pipelines depend on clean email |
| **Negative business values** (qty, price, amount) | Sign-error accounting | Negatives are valid only for refunds — must be tagged, not silently accepted |
| **Orphan FK references** | Ghost transactions | Transactions referencing non-existent customers or orders inflate churn metrics |

---

## 3. Client A — CSV Files

### 3.1 `Customer.csv`

**EDA SQL:**
```sql
-- LANDING.CLIENT_A_CUSTOMERS is populated via COPY INTO (see 01_ingestion)

-- 3.1.1 Total rows vs distinct customer_id
SELECT COUNT(*)                            AS total_rows,
       COUNT(DISTINCT customer_id)         AS distinct_ids,
       COUNT(*) - COUNT(DISTINCT customer_id) AS duplicate_count
FROM   LANDING.CLIENT_A_CUSTOMERS;
-- Finding: 23 total rows, 22 distinct → 1 exact duplicate (CUST-A-0001)

-- 3.1.2 Null / empty critical fields
SELECT customer_id,
       IFF(TRIM(first_name)  = '' OR first_name  IS NULL, 'Y', 'N') AS missing_first_name,
       IFF(TRIM(last_name)   = '' OR last_name   IS NULL, 'Y', 'N') AS missing_last_name,
       IFF(TRIM(email)       = '' OR email       IS NULL, 'Y', 'N') AS missing_email,
       IFF(TRIM(loyalty_tier)= '' OR loyalty_tier IS NULL,'Y', 'N') AS missing_tier
FROM   LANDING.CLIENT_A_CUSTOMERS
WHERE  TRIM(first_name)   = '' OR first_name   IS NULL
   OR  TRIM(last_name)    = '' OR last_name    IS NULL
   OR  TRIM(email)        = '' OR email        IS NULL
   OR  TRIM(loyalty_tier) = '' OR loyalty_tier IS NULL;
/*
Findings:
  CUST-A-0003 → missing loyalty_tier
  CUST-A-0004 → missing first_name, last_name, email
  CUST-A-0008 → missing loyalty_tier
  CUST-A-0011 → missing loyalty_tier
  CUST-A-0015 → missing email
  CUST-A-0017 → missing loyalty_tier
  CUST-A-0040 → all fields null (ghost row)
*/

-- 3.1.3 Invalid email format
SELECT customer_id, email
FROM   LANDING.CLIENT_A_CUSTOMERS
WHERE  email IS NOT NULL
  AND  TRIM(email) <> ''
  AND  NOT REGEXP_LIKE(email, '^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$');
/*
Findings:
  CUST-A-0005 → cevans@example      (missing TLD)
  CUST-A-0033 → jchen@@example..com (double @ and double dot)
*/

-- 3.1.4 Allowed loyalty_tier values
SELECT loyalty_tier, COUNT(*) AS cnt
FROM   LANDING.CLIENT_A_CUSTOMERS
GROUP BY loyalty_tier
ORDER BY cnt DESC;
-- Finding: NULLs appear as a tier — not a valid enum value
```

**Anomaly Summary — Customer A:**

| Anomaly | Count | Rows |
|---------|-------|------|
| Exact duplicate (customer_id) | 1 | CUST-A-0001 |
| Missing first/last name | 2 | CUST-A-0004, CUST-A-0040 |
| Missing email | 3 | CUST-A-0004, CUST-A-0015, CUST-A-0040 |
| Missing loyalty_tier | 4 | CUST-A-0003, 0008, 0011, 0017 |
| Invalid email format | 2 | CUST-A-0005, CUST-A-0033 |
| Ghost / null-heavy row | 1 | CUST-A-0040 |

---

### 3.2 `Orders.csv`

```sql
-- 3.2.1 Duplicate order_id
SELECT order_id, COUNT(*) AS cnt
FROM   LANDING.CLIENT_A_ORDERS
GROUP BY order_id
HAVING cnt > 1;
-- Finding: ORD-5001 appears twice

-- 3.2.2 Missing order_date
SELECT order_id, customer_id, order_date
FROM   LANDING.CLIENT_A_ORDERS
WHERE  order_date IS NULL OR TRIM(order_date) = '';
-- Finding: ORD-5005, ORD-5008, ORD-5019

-- 3.2.3 Orphan customer_id (no matching customer)
SELECT o.order_id, o.customer_id
FROM   LANDING.CLIENT_A_ORDERS o
LEFT JOIN LANDING.CLIENT_A_CUSTOMERS c ON o.customer_id = c.customer_id
WHERE  c.customer_id IS NULL;
-- Finding: ORD-5004 → CUST-A-9999 does not exist

-- 3.2.4 Invalid order_status values
SELECT DISTINCT order_status FROM LANDING.CLIENT_A_ORDERS;
-- Finding: COMPLETED, CANCELLED, PENDING — all valid; no free-text garbage
```

**Anomaly Summary — Orders A:**

| Anomaly | Count | Rows |
|---------|-------|------|
| Duplicate order_id | 1 | ORD-5001 |
| Missing order_date | 3 | ORD-5005, ORD-5008, ORD-5019 |
| Orphan customer FK | 1 | ORD-5004 → CUST-A-9999 |

---

### 3.3 `Products.csv`

```sql
-- 3.3.1 Duplicate SKU
SELECT sku, COUNT(*) cnt FROM LANDING.CLIENT_A_PRODUCTS GROUP BY sku HAVING cnt > 1;
-- Finding: SKU-A-003

-- 3.3.2 Negative or zero unit_price
SELECT sku, product_name, unit_price
FROM   LANDING.CLIENT_A_PRODUCTS
WHERE  TRY_TO_DECIMAL(unit_price, 10, 2) <= 0;
-- Finding: SKU-A-011 → -9.99; SKU-A-999 → 0.00

-- 3.3.3 Anomalous category / unknown product
SELECT * FROM LANDING.CLIENT_A_PRODUCTS WHERE UPPER(category) = 'UNKNOWN' OR UPPER(product_name) = 'UNKNOWN PRODUCT';
-- Finding: SKU-A-999
```

---

## 4. Client A — XML Transactions (7 files)

XML is loaded into a single VARIANT column `raw_xml` in `LANDING.CLIENT_A_TRANSACTIONS_XML`. EDA uses Snowflake's `XMLGET` and lateral flatten.

```sql
-- 4.1 Total transaction records parsed
SELECT COUNT(*) FROM LANDING.CLIENT_A_TRANSACTIONS_XML,
       LATERAL FLATTEN(input => raw_xml:"$"."SalesData"."Transaction");
-- (Baseline count across all 7 files)

-- 4.2 Duplicate TransactionID
SELECT txn_id, COUNT(*) AS cnt
FROM (
    SELECT XMLGET(t.value, 'TransactionID'):"$"::STRING AS txn_id
    FROM   LANDING.CLIENT_A_TRANSACTIONS_XML,
           LATERAL FLATTEN(input => raw_xml:"$"."SalesData"."Transaction") t
)
GROUP BY txn_id
HAVING cnt > 1;
-- Finding: TXN-1001 appears twice (files 1 & 2)

-- 4.3 Empty / null TransactionID
SELECT *
FROM (
    SELECT XMLGET(t.value, 'TransactionID'):"$"::STRING AS txn_id,
           t.value AS raw
    FROM   LANDING.CLIENT_A_TRANSACTIONS_XML,
           LATERAL FLATTEN(input => raw_xml:"$"."SalesData"."Transaction") t
)
WHERE txn_id IS NULL OR TRIM(txn_id) = '';
-- Finding: One record with empty <TransactionID> (TXN-1002 stub)

-- 4.4 Negative quantities per item
SELECT txn_id, sku, qty
FROM (
    SELECT XMLGET(t.value, 'TransactionID'):"$"::STRING AS txn_id,
           XMLGET(i.value, 'SKU'):"$"::STRING          AS sku,
           TRY_TO_NUMBER(XMLGET(i.value, 'Quantity'):"$"::STRING) AS qty
    FROM   LANDING.CLIENT_A_TRANSACTIONS_XML,
           LATERAL FLATTEN(input => raw_xml:"$"."SalesData"."Transaction") t,
           LATERAL FLATTEN(input => t.value:"Items"."Item")                i
)
WHERE qty < 0;
-- Finding: TXN-1001 (SKU-A-002 qty=-1), TXN-1003 (SKU-A-004 qty=-2)

-- 4.5 Negative payment amounts
SELECT txn_id, pay_amount
FROM (
    SELECT XMLGET(t.value, 'TransactionID'):"$"::STRING               AS txn_id,
           TRY_TO_NUMBER(XMLGET(t.value:"Payment", 'Amount'):"$"::STRING) AS pay_amount
    FROM   LANDING.CLIENT_A_TRANSACTIONS_XML,
           LATERAL FLATTEN(input => raw_xml:"$"."SalesData"."Transaction") t
)
WHERE pay_amount < 0;
-- Finding: TXN-1005 (−89.99), TXN-1017 (−49.99) — likely refunds

-- 4.6 Missing SKU in items
SELECT txn_id, sku
FROM (
    SELECT XMLGET(t.value, 'TransactionID'):"$"::STRING AS txn_id,
           XMLGET(i.value, 'SKU'):"$"::STRING           AS sku
    FROM   LANDING.CLIENT_A_TRANSACTIONS_XML,
           LATERAL FLATTEN(input => raw_xml:"$"."SalesData"."Transaction") t,
           LATERAL FLATTEN(input => t.value:"Items"."Item")                i
)
WHERE sku IS NULL OR TRIM(sku) = '';
-- Finding: TXN-1006, TXN-1017

-- 4.7 Inconsistent nesting — <LastLastName> instead of <LastName>
SELECT txn_id
FROM (
    SELECT XMLGET(t.value, 'TransactionID'):"$"::STRING AS txn_id,
           XMLGET(t.value:"Order"."Customer"."Name", 'LastLastName') AS odd_field
    FROM   LANDING.CLIENT_A_TRANSACTIONS_XML,
           LATERAL FLATTEN(input => raw_xml:"$"."SalesData"."Transaction") t
)
WHERE odd_field IS NOT NULL;
-- Finding: The duplicate TXN-1001 uses <LastLastName> — structural schema drift

-- 4.8 Extra nested elements (Metadata, Tags, Preferences, Notes, Fees)
-- Documented as informational — these fields are captured in raw VARIANT; not rejected
SELECT txn_id,
       CASE WHEN t.value:"Order"."Customer"."Metadata"  IS NOT NULL THEN 'Metadata'  END AS extra1,
       CASE WHEN t.value:"Order"."Customer"."Tags"       IS NOT NULL THEN 'Tags'      END AS extra2,
       CASE WHEN t.value:"Order"."Customer"."Preferences"IS NOT NULL THEN 'Preferences'END AS extra3,
       CASE WHEN t.value:"Payment"."Fees"                IS NOT NULL THEN 'Fees'      END AS extra4
FROM   LANDING.CLIENT_A_TRANSACTIONS_XML,
       LATERAL FLATTEN(input => raw_xml:"$"."SalesData"."Transaction") t,
       LATERAL (SELECT XMLGET(t.value,'TransactionID'):"$"::STRING AS txn_id) x
WHERE  extra1 IS NOT NULL OR extra2 IS NOT NULL OR extra3 IS NOT NULL OR extra4 IS NOT NULL;
```

**Anomaly Summary — XML Transactions A:**

| Anomaly | Count | Detail |
|---------|-------|--------|
| Duplicate TransactionID | ≥1 | TXN-1001 |
| Empty TransactionID | 1 | TXN-1002 stub |
| Negative item quantity | ≥4 | TXN-1001, 1003, across other files |
| Negative payment amount | ≥2 | TXN-1005, TXN-1017 (refunds) |
| Empty SKU | ≥2 | TXN-1006, TXN-1017 |
| Schema drift (field rename) | 1 | `<LastLastName>` in duplicate TXN-1001 |
| Extra nested elements | Several | Metadata, Tags, Preferences, Notes, Fees |

---

## 5. Client B / C — CSV + JSON

### 5.1 `Customer.CSV`

```sql
-- 5.1.1 Duplicates
SELECT customer_id, COUNT(*) AS cnt FROM LANDING.CLIENT_C_CUSTOMERS GROUP BY customer_id HAVING cnt>1;
-- Finding: C-CUST-5001 duplicated

-- 5.1.2 Invalid emails
SELECT customer_id, email
FROM   LANDING.CLIENT_C_CUSTOMERS
WHERE  email IS NOT NULL AND TRIM(email) <> ''
  AND  NOT REGEXP_LIKE(email, '^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$');
-- Finding: C-CUST-5006 (noemail@), C-CUST-5020 (jchen@@example..com)

-- 5.1.3 Null-heavy rows
SELECT * FROM LANDING.CLIENT_C_CUSTOMERS
WHERE  customer_id IS NULL OR TRIM(customer_id) = ''
    OR (customer_name IS NULL AND email IS NULL);
-- Finding: C-CUST-5099
```

### 5.2 `Payments.csv`

```sql
-- 5.2.1 Duplicate payment_id
SELECT payment_id, COUNT(*) FROM LANDING.CLIENT_C_PAYMENTS GROUP BY payment_id HAVING COUNT(*)>1;
-- Finding: PAY-C-0001

-- 5.2.2 Negative amounts
SELECT payment_id, amount, status
FROM   LANDING.CLIENT_C_PAYMENTS
WHERE  TRY_TO_DECIMAL(amount,10,2) < 0;
-- Finding: PAY-C-0005 (−10.00, status=REFUNDED), PAY-C-0017 (−49.99, status=REFUNDED)
-- Note: negative + REFUNDED is VALID business logic — these are legitimate refund events
-- Action: accept with is_refund=TRUE flag

-- 5.2.3 Zero-amount settled payments
SELECT payment_id, order_id, amount, status
FROM   LANDING.CLIENT_C_PAYMENTS
WHERE  TRY_TO_DECIMAL(amount,10,2) = 0 AND status = 'SETTLED';
-- Finding: PAY-C-0007, PAY-C-0008 — suspicious; flagged for review
```

### 5.3 `transactions.json`

JSON is loaded into VARIANT column in `LANDING.CLIENT_C_TRANSACTIONS_JSON`.

```sql
-- 5.3.1 Duplicate transaction id
SELECT txn_id, COUNT(*) AS cnt
FROM (
    SELECT t.value:id::STRING AS txn_id
    FROM   LANDING.CLIENT_C_TRANSACTIONS_JSON,
           LATERAL FLATTEN(input => raw_json:transactions) t
)
GROUP BY txn_id HAVING cnt > 1;
-- Finding: C-TXN-3001 duplicated (second instance has empty items array)

-- 5.3.2 Null order date
SELECT t.value:id::STRING AS txn_id, t.value:order:date AS order_date
FROM   LANDING.CLIENT_C_TRANSACTIONS_JSON,
       LATERAL FLATTEN(input => raw_json:transactions) t
WHERE  t.value:order:date IS NULL;
-- Finding: C-TXN-3004

-- 5.3.3 Null order id
SELECT t.value:id::STRING AS txn_id, t.value:order:id AS order_id
FROM   LANDING.CLIENT_C_TRANSACTIONS_JSON,
       LATERAL FLATTEN(input => raw_json:transactions) t
WHERE  t.value:order:id IS NULL;
-- Finding: C-TXN-3005

-- 5.3.4 Negative or zero quantity
SELECT t.value:id::STRING AS txn_id, i.value:sku::STRING AS sku, i.value:qty::INT AS qty
FROM   LANDING.CLIENT_C_TRANSACTIONS_JSON,
       LATERAL FLATTEN(input => raw_json:transactions) t,
       LATERAL FLATTEN(input => t.value:items)          i
WHERE  i.value:qty::INT <= 0;
-- Finding: C-TXN-3003 (qty=-3), C-TXN-3007 (qty=0)

-- 5.3.5 Empty items array (no line items)
SELECT t.value:id::STRING AS txn_id, ARRAY_SIZE(t.value:items) AS item_count
FROM   LANDING.CLIENT_C_TRANSACTIONS_JSON,
       LATERAL FLATTEN(input => raw_json:transactions) t
WHERE  ARRAY_SIZE(t.value:items) = 0;
-- Finding: C-TXN-3001 duplicate has 0 items

-- 5.3.6 Invalid customer email
SELECT t.value:id::STRING AS txn_id, t.value:order:customer:email::STRING AS email
FROM   LANDING.CLIENT_C_TRANSACTIONS_JSON,
       LATERAL FLATTEN(input => raw_json:transactions) t
WHERE  t.value:order:customer:email IS NOT NULL
  AND  NOT REGEXP_LIKE(t.value:order:customer:email::STRING,
           '^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$');
-- Finding: C-TXN-3006 (noemail@)

-- 5.3.7 Invalid customer reference (not in customers table)
SELECT DISTINCT t.value:order:customer:id::STRING AS cust_id
FROM   LANDING.CLIENT_C_TRANSACTIONS_JSON,
       LATERAL FLATTEN(input => raw_json:transactions) t
WHERE  t.value:order:customer:id::STRING NOT IN (
    SELECT customer_id FROM LANDING.CLIENT_C_CUSTOMERS
);
-- Finding: C-CUST-9999

-- 5.3.8 Extra / unexpected nested fields
SELECT t.value:id::STRING AS txn_id
FROM   LANDING.CLIENT_C_TRANSACTIONS_JSON,
       LATERAL FLATTEN(input => raw_json:transactions) t
WHERE  t.value:metadata IS NOT NULL
   OR  t.value:shipping IS NOT NULL
   OR  t.value:tags IS NOT NULL;
-- Finding: several records throughout the extended dataset
```

---

## 6. Cross-Client Anomaly Summary

| Category | Client A CSV | Client A XML | Client B/C CSV | Client B/C JSON |
|----------|:-----------:|:------------:|:--------------:|:---------------:|
| Duplicate PK | ✅ | ✅ | ✅ | ✅ |
| Missing required fields | ✅ | ✅ | ✅ | ✅ |
| Invalid email format | ✅ | ✅ | ✅ | ✅ |
| Negative quantities | — | ✅ | — | ✅ |
| Negative amounts (non-refund) | — | ✅ | ✅ | — |
| Negative amounts (refund, valid) | — | — | ✅ | — |
| Zero-amount anomaly | ✅ | ✅ | ✅ | ✅ |
| Orphan FK (customer) | ✅ | — | ✅ | ✅ |
| Orphan FK (order) | — | — | — | ✅ |
| Schema drift / extra fields | — | ✅ | — | ✅ |
| Client label mismatch | — | — | ✅ | ✅ |
| Empty items array | — | — | — | ✅ |

---

## 7. Business Rule Decisions from EDA

| Rule ID | Finding | Decision | Rationale |
|---------|---------|----------|-----------|
| BRD-01 | Duplicate PKs | Keep first occurrence by file sort order; move extras to `QUARANTINE` | Idempotent dedup using `ROW_NUMBER() OVER (PARTITION BY id ORDER BY _loaded_at)` |
| BRD-02 | Missing TransactionID / OrderID | Quarantine entire row | A fact without a natural key cannot be disambiguated |
| BRD-03 | Missing customer name | Substitute `'UNKNOWN'`; set `dq_flag` | Name is display-only; not an analytic key |
| BRD-04 | Missing email | Set to NULL; set `dq_flag`; do NOT reject | Email is optional in the canonical model |
| BRD-05 | Invalid email format | Set to NULL; tag `email_invalid=TRUE`; keep row | Reject would lose revenue attribution |
| BRD-06 | Negative quantities | If status indicates return/refund: accept; else quarantine | Refund lines are legitimate; data-entry negatives are not |
| BRD-07 | Negative payment amount + REFUNDED status | Accept as `is_refund=TRUE`; store `ABS(amount)` in fact | Industry standard — refunds reduce net revenue |
| BRD-08 | Negative payment amount + SETTLED/other | Quarantine | No business justification |
| BRD-09 | Orphan customer FK | Keep transaction; set `customer_sk = -1` (Unknown member) | Never lose revenue; use Unknown dim member |
| BRD-10 | Extra / unexpected XML/JSON fields | Store raw VARIANT in landing; ignore in canonical | Schema evolution — fields may become required later |
| BRD-11 | Zero unit_price with `is_active=FALSE` | Quarantine product row | Pricing error |
| BRD-12 | Zero-amount SETTLED payment | Flag `dq_flag`; keep | May be promotional orders; needs analyst review |
| BRD-13 | Schema drift (`<LastLastName>`) | Map to `last_name`; log in `DQ_LOG` | Best-effort field mapping |
| BRD-14 | Client label mismatch (folder says B, data says C) | Accept as `client_id='CLIENT_B'`; log | Operational metadata overrides file content for routing |
| BRD-15 | Ghost / all-null rows | Quarantine immediately | No analytic value |

---

## 8. Data Flow Diagram

```mermaid
flowchart TD
    subgraph SOURCES["Source Systems"]
        S1["Client A<br/>CSV Files<br/>(Customer, Orders, Products)"]
        S2["Client A<br/>XML Files<br/>(Transactions 1–7)"]
        S3["Client B/C<br/>CSV Files<br/>(Customer, Orders, Products, Payments)"]
        S4["Client B/C<br/>JSON File<br/>(transactions.json)"]
    end

    subgraph STORAGE["Cloud / Local Storage"]
        ST1["Snowflake Internal Stage<br/>@RAW_STAGE/client_a/"]
        ST2["Snowflake Internal Stage<br/>@RAW_STAGE/client_b/"]
    end

    subgraph LANDING["LANDING Schema (Raw)"]
        L1["CLIENT_A_CUSTOMERS"]
        L2["CLIENT_A_ORDERS"]
        L3["CLIENT_A_PRODUCTS"]
        L4["CLIENT_A_TRANSACTIONS_XML<br/>(VARIANT)"]
        L5["CLIENT_C_CUSTOMERS"]
        L6["CLIENT_C_ORDERS"]
        L7["CLIENT_C_PRODUCTS"]
        L8["CLIENT_C_PAYMENTS"]
        L9["CLIENT_C_TRANSACTIONS_JSON<br/>(VARIANT)"]
    end

    subgraph EDA["EDA Layer (02_eda)"]
        E1["Anomaly Detection Queries"]
        E2["DQ Summary Views"]
    end

    subgraph DQ["STAGING Schema (Data Quality)"]
        Q1["QUARANTINE Tables"]
        DQV["DQ_VIOLATION_LOG"]
        C1["STG_CUSTOMERS (cleaned)"]
        C2["STG_ORDERS (cleaned)"]
        C3["STG_PRODUCTS (cleaned)"]
        C4["STG_TRANSACTIONS (cleaned, flattened)"]
        C5["STG_PAYMENTS (cleaned)"]
        C6["STG_ORDER_ITEMS (cleaned)"]
    end

    subgraph CANONICAL["PRESENTATION Schema (Kimball Star)"]
        D1["DIM_DATE"]
        D2["DIM_CUSTOMER (SCD2)"]
        D3["DIM_PRODUCT (SCD2)"]
        D4["DIM_PAYMENT_METHOD"]
        D5["DIM_CHANNEL"]
        D6["DIM_CLIENT"]
        F1["FCT_TRANSACTIONS"]
        F2["FCT_ORDER_ITEMS"]
    end

    S1 --> ST1
    S2 --> ST1
    S3 --> ST2
    S4 --> ST2

    ST1 -->|COPY INTO| L1
    ST1 -->|COPY INTO| L2
    ST1 -->|COPY INTO| L3
    ST1 -->|COPY INTO XML VARIANT| L4
    ST2 -->|COPY INTO| L5
    ST2 -->|COPY INTO| L6
    ST2 -->|COPY INTO| L7
    ST2 -->|COPY INTO| L8
    ST2 -->|COPY INTO JSON VARIANT| L9

    L1 --> E1
    L2 --> E1
    L3 --> E1
    L4 --> E1
    L5 --> E1
    L6 --> E1
    L7 --> E1
    L8 --> E1
    L9 --> E1

    E1 --> E2

    L1 --> C1
    L5 --> C1
    L2 --> C2
    L6 --> C2
    L3 --> C3
    L7 --> C3
    L4 --> C4
    L9 --> C4
    L8 --> C5
    L4 --> C6
    L9 --> C6

    C1 -->|MERGE SCD2| D2
    C3 -->|MERGE SCD2| D3
    C2 --> F1
    C4 --> F1
    C5 --> F1
    C6 --> F2
    D1 --> F1
    D2 --> F1
    D3 --> F2
    D4 --> F1
    D5 --> F1
    D6 --> F1

    C1 -->|failed rows| Q1
    C2 -->|failed rows| Q1
    C3 -->|failed rows| Q1
    C4 -->|failed rows| Q1
    C5 -->|failed rows| Q1
    Q1 --> DQV
```

---

## 9. Relational / Dimensional Model Diagram

```mermaid
erDiagram
    DIM_DATE {
        int     date_sk PK
        date    calendar_date
        int     year
        int     quarter
        int     month
        string  month_name
        int     week_of_year
        int     day_of_month
        int     day_of_week
        string  day_name
        boolean is_weekend
        boolean is_holiday
    }

    DIM_CUSTOMER {
        int     customer_sk PK
        string  customer_id
        string  client_id
        string  first_name
        string  last_name
        string  email
        string  loyalty_tier
        string  segment
        string  signup_source
        boolean is_active
        boolean email_valid
        date    eff_start_date
        date    eff_end_date
        boolean is_current
        boolean dq_flag
    }

    DIM_PRODUCT {
        int     product_sk PK
        string  sku
        string  client_id
        string  product_name
        string  category
        decimal unit_price
        string  currency
        boolean is_active
        date    eff_start_date
        date    eff_end_date
        boolean is_current
        boolean dq_flag
    }

    DIM_PAYMENT_METHOD {
        int    payment_method_sk PK
        string method_code
        string method_name
        string method_group
    }

    DIM_CHANNEL {
        int    channel_sk PK
        string channel_code
        string channel_name
        string channel_type
    }

    DIM_CLIENT {
        int    client_sk PK
        string client_id
        string client_name
        string data_format
        string region
    }

    FCT_TRANSACTIONS {
        int     transaction_sk PK
        string  transaction_id
        int     order_date_sk FK
        int     customer_sk FK
        int     payment_method_sk FK
        int     channel_sk FK
        int     client_sk FK
        string  order_id
        decimal payment_amount
        string  payment_currency
        boolean is_refund
        string  order_status
        string  source_system
        boolean dq_flag
        string  dq_notes
        timestamp loaded_at
    }

    FCT_ORDER_ITEMS {
        int     order_item_sk PK
        string  transaction_id
        int     product_sk FK
        int     order_date_sk FK
        int     client_sk FK
        string  sku
        int     quantity
        decimal unit_price
        decimal line_total
        string  currency
        boolean is_refund_line
        boolean dq_flag
        timestamp loaded_at
    }

    DIM_DATE        ||--o{ FCT_TRANSACTIONS : "order_date_sk"
    DIM_CUSTOMER    ||--o{ FCT_TRANSACTIONS : "customer_sk"
    DIM_PAYMENT_METHOD ||--o{ FCT_TRANSACTIONS : "payment_method_sk"
    DIM_CHANNEL     ||--o{ FCT_TRANSACTIONS : "channel_sk"
    DIM_CLIENT      ||--o{ FCT_TRANSACTIONS : "client_sk"
    DIM_PRODUCT     ||--o{ FCT_ORDER_ITEMS  : "product_sk"
    DIM_DATE        ||--o{ FCT_ORDER_ITEMS  : "order_date_sk"
    DIM_CLIENT      ||--o{ FCT_ORDER_ITEMS  : "client_sk"
    FCT_TRANSACTIONS ||--o{ FCT_ORDER_ITEMS : "transaction_id"
```

---

## 10. Key EDA Decisions Before Modelling

1. **Why a Date Dimension?** All three sources carry `order_date`. Dates are inconsistently populated (some null). A pre-generated `DIM_DATE` allows queries to filter by `year/quarter/month` without relying on a potentially-null FK — missing dates resolve to the `-1 / Unknown` member.

2. **Why not a Geography Dimension?** None of the source files contain address, city, country, or region data for either customers or transactions. Forcing a geography dimension would produce an empty table. This can be added later if the sources are enriched.

3. **Why two fact tables?** `FCT_TRANSACTIONS` tracks payment-level grain (one row per transaction). `FCT_ORDER_ITEMS` tracks product-level grain (one row per SKU per transaction). Combining them into one fact would create a fan-out problem for payment aggregations (the classic "double-counting trap" in Kimball modelling).

4. **Negative amount strategy:** Refunds (`REFUNDED` status + negative amount) are **not** sign-reversed in staging. They flow into the fact table with `is_refund=TRUE`. Analytic queries use `SUM(CASE WHEN NOT is_refund THEN payment_amount ELSE 0 END)` for gross revenue and include refunds for net revenue. This is standard financial reporting practice.

5. **SCD Type 2 for customers and products:** Loyalty tier and product pricing are attributes that change over time and directly affect business analysis. SCD2 allows "what tier was the customer when they transacted?" to be answerable without restatement.
