# Canonical Data Model — Kimball Dimensional Design

> **Author:** Staff Data Engineer  
> **Domain:** Financial Transactions (Multi-client, Multi-format)  
> **Modelling Approach:** Kimball Bus Architecture — Star Schema  
> **Target Platform:** Snowflake (PRESENTATION schema)

---

## 1. Why Kimball?

The Kimball approach was chosen over Inmon (3NF enterprise warehouse) and Data Vault for the following reasons:

| Criterion | Kimball ✅ | Inmon | Data Vault |
|-----------|-----------|-------|-----------|
| Query performance (BI/analytics) | Denormalized stars — fast aggregations | Requires many joins | Hub-Link-Sat model adds join complexity |
| Business user accessibility | Intuitive fact/dim naming | ERD-style, technical | Opaque for business consumers |
| Incremental delivery | Stars can be delivered per business process | Full warehouse needed upfront | Good but higher onboarding cost |
| Multi-source integration | Bus Matrix aligns sources to shared dims | Source-specific systems | Excellent but overkill at this scale |
| Snowflake fit | Wide tables, clustering on date keys, zero-copy cloning | Fine | Fine |

**Tradeoffs accepted:**
- SCD2 dimensions add row-count overhead. Mitigated with Snowflake automatic clustering on `eff_start_date`.
- Denormalization means product name / customer name is repeated in the dim. Mitigated by Snowflake's columnar compression.
- No history in fact tables — historical context lives in dims via date-bounded lookups. This is standard Kimball and acceptable for the use case.

---

## 2. Business Process Matrix (Bus Matrix)

The Bus Matrix maps each business process to the shared conformed dimensions it uses.

| Business Process | DIM_DATE | DIM_CUSTOMER | DIM_PRODUCT | DIM_PAYMENT_METHOD | DIM_CHANNEL | DIM_CLIENT |
|-----------------|:--------:|:------------:|:-----------:|:------------------:|:-----------:|:-----------:|
| Transaction (payment) | ✅ | ✅ | — | ✅ | ✅ | ✅ |
| Order Line Item | ✅ | — | ✅ | — | — | ✅ |

> **Principle:** Facts must only reference dimensions. Never join fact to fact.  
> Product-level analysis is done via `FCT_ORDER_ITEMS` joined to `DIM_PRODUCT`.  
> Revenue analysis is done via `FCT_TRANSACTIONS` joined to `DIM_CUSTOMER` and `DIM_DATE`.

---

## 3. Grain Definitions

### FCT_TRANSACTIONS
**Grain:** One row per financial transaction (payment event).  
**Natural key:** `transaction_id` (source system)  
**Why this grain:** The lowest unit of financial accountability. All payment KPIs (gross revenue, refunds, net revenue, AOV) are computed at this level.

### FCT_ORDER_ITEMS
**Grain:** One row per SKU per transaction (line item).  
**Natural key:** `(transaction_id, sku)`  
**Why this grain:** Product-level analysis (units sold, revenue per SKU, category performance) requires this grain. Collapsing it into the transaction fact would require aggregation before joining to `DIM_PRODUCT`, losing the ability to filter on product attributes.

---

## 4. Dimension Design

### 4.1 DIM_DATE

**Why included:** All three source systems carry `order_date`. Date dimensions enable:
- Fiscal period filtering without transforming dates in every query
- Calendar intelligence (is_weekend, is_holiday)
- YTD / QTD / MTD comparisons via simple integer key lookups

**Generation:** Pre-populated for the range `2020-01-01` to `2030-12-31` via a SQL generator (see `04_canonical_ddl/02_dim_date.sql`). No source rows needed.

**Date SK pattern:** `YYYYMMDD` integer (e.g., `20251110`) — deterministic, human-readable, sorts correctly, no surrogate key sequence needed.

**Missing date handling:** All facts with a missing `order_date` receive `date_sk = -1`, pointing to an "Unknown" sentinel row in `DIM_DATE`.

```
DIM_DATE columns:
  date_sk          INT        PK  (YYYYMMDD)
  calendar_date    DATE
  year             INT
  quarter          INT        (1–4)
  month            INT        (1–12)
  month_name       VARCHAR
  week_of_year     INT
  day_of_month     INT
  day_of_week      INT        (0=Sun, 6=Sat)
  day_name         VARCHAR
  is_weekend       BOOLEAN
  is_holiday       BOOLEAN    (placeholder; requires holiday calendar feed)
  fiscal_year      INT        (same as year unless org has non-calendar fiscal year)
  fiscal_quarter   INT
```

**Geography Dimension: NOT included**  
None of the source files contain geographic data (address, city, country, region, postal code). Including an empty dimension would violate Kimball's principle of only adding dimensions that are grain-level descriptors with actual data. If address data is added to customer records in a future sprint, `DIM_GEOGRAPHY` should be created and linked to `DIM_CUSTOMER` via a role-playing FK.

---

### 4.2 DIM_CUSTOMER — SCD Type 2

**Why SCD2:** `loyalty_tier` and `segment` directly affect business logic (tiered pricing, marketing eligibility, churn analysis). Without SCD2, "what tier was this customer when they transacted last November?" cannot be answered without a full restatement of the fact table.

**SCD2 mechanism:** Managed via MERGE in transformation SQL (see `05_transformation/02_load_dim_customer.sql`). New versions are inserted; old versions have `eff_end_date` and `is_current = FALSE` set.

**Unknown member:** `customer_sk = -1` row represents orphan foreign keys (transactions with no matching customer).

```
DIM_CUSTOMER columns:
  customer_sk        INT        PK  (sequence, surrogate)
  customer_id        VARCHAR    (source natural key)
  client_id          VARCHAR    (CLIENT_A, CLIENT_B)
  first_name         VARCHAR
  last_name          VARCHAR
  full_name          VARCHAR    (computed: first || ' ' || last)
  email              VARCHAR    (NULL if invalid or missing)
  email_valid        BOOLEAN
  loyalty_tier       VARCHAR    (BRONZE, SILVER, GOLD, PLATINUM, NULL→UNKNOWN)
  segment            VARCHAR    (VIP, REGULAR, NEW, UNKNOWN)
  signup_source      VARCHAR
  is_active          BOOLEAN
  eff_start_date     DATE       (SCD2)
  eff_end_date       DATE       (SCD2 — 9999-12-31 for current)
  is_current         BOOLEAN
  dq_flag            BOOLEAN
  dq_notes           VARCHAR
  _loaded_at         TIMESTAMP
  _source_file       VARCHAR
```

---

### 4.3 DIM_PRODUCT — SCD Type 2

**Why SCD2:** `unit_price` changes over time. Analyzing margin requires knowing what the price was at time of transaction, not the current price.

**Unknown member:** `product_sk = -1` for line items where SKU is missing or not found.

```
DIM_PRODUCT columns:
  product_sk         INT        PK
  sku                VARCHAR
  client_id          VARCHAR
  product_name       VARCHAR
  category           VARCHAR
  unit_price         NUMBER(10,2)
  currency           VARCHAR(3)
  is_active          BOOLEAN
  eff_start_date     DATE
  eff_end_date       DATE
  is_current         BOOLEAN
  dq_flag            BOOLEAN
  _loaded_at         TIMESTAMP
```

---

### 4.4 DIM_PAYMENT_METHOD — SCD Type 1

**Why SCD1:** Payment methods (CreditCard, PayPal, BankTransfer) rarely change their business meaning. A type-change (e.g., renaming) should overwrite; no history needed.

```
DIM_PAYMENT_METHOD columns:
  payment_method_sk  INT        PK
  method_code        VARCHAR    (CreditCard, PayPal, etc.)
  method_name        VARCHAR    (friendly label)
  method_group       VARCHAR    (Card, Wallet, Bank)
```

**Seed data:** Populated at deploy time from a known list, not from source files (see `04_canonical_ddl/04_dim_payment_method.sql`).

---

### 4.5 DIM_CHANNEL — SCD Type 1

**Why included:** Client A transactions carry `channel` (Web, Mobile). Important for omni-channel revenue attribution.

```
DIM_CHANNEL columns:
  channel_sk         INT        PK
  channel_code       VARCHAR
  channel_name       VARCHAR
  channel_type       VARCHAR    (Online, Offline, API)
```

---

### 4.6 DIM_CLIENT — SCD Type 1

**Why included:** This is a multi-tenant pipeline. Every fact row must be attributable to a source client for data governance, billing, and debugging. The client dimension also carries `data_format` — useful for tracing lineage by format type.

```
DIM_CLIENT columns:
  client_sk          INT        PK
  client_id          VARCHAR    (CLIENT_A, CLIENT_B)
  client_name        VARCHAR
  data_format        VARCHAR    (CSV+XML, CSV+JSON)
  region             VARCHAR
  onboarded_date     DATE
```

---

## 5. Fact Table Design

### 5.1 FCT_TRANSACTIONS

```
FCT_TRANSACTIONS columns:
  transaction_sk        INT            PK  (surrogate)
  transaction_id        VARCHAR        (natural key — source)
  order_date_sk         INT            FK → DIM_DATE
  customer_sk           INT            FK → DIM_CUSTOMER
  payment_method_sk     INT            FK → DIM_PAYMENT_METHOD
  channel_sk            INT            FK → DIM_CHANNEL
  client_sk             INT            FK → DIM_CLIENT
  order_id              VARCHAR        (degenerate dimension — stored in fact)
  order_status          VARCHAR        (degenerate dimension)
  payment_amount        NUMBER(14,2)   (signed — positive=sale, negative=refund)
  payment_currency      VARCHAR(3)
  is_refund             BOOLEAN
  source_system         VARCHAR        (XML, CSV, JSON)
  dq_flag               BOOLEAN
  dq_notes              VARCHAR
  _loaded_at            TIMESTAMP
  _batch_id             VARCHAR
```

**Degenerate dimensions:** `order_id` and `order_status` are stored directly in the fact (not in a separate dimension) because they carry no additional descriptive attributes and would produce a dimension with only a key column.

**Additive measures:** `payment_amount` is fully additive across all dimensions (with sign-aware SUM for refunds).

---

### 5.2 FCT_ORDER_ITEMS

```
FCT_ORDER_ITEMS columns:
  order_item_sk         INT            PK
  transaction_id        VARCHAR        (degenerate — links back to FCT_TRANSACTIONS)
  product_sk            INT            FK → DIM_PRODUCT
  order_date_sk         INT            FK → DIM_DATE
  client_sk             INT            FK → DIM_CLIENT
  sku                   VARCHAR        (degenerate)
  quantity              INT            (signed — negative for return lines)
  unit_price            NUMBER(10,2)
  line_total            NUMBER(14,2)   (quantity * unit_price)
  currency              VARCHAR(3)
  is_refund_line        BOOLEAN
  dq_flag               BOOLEAN
  _loaded_at            TIMESTAMP
  _batch_id             VARCHAR
```

**Semi-additive note:** `unit_price` is NOT additive. Only `line_total` and `quantity` are summed across rows.

---

## 6. Surrogate Key Strategy

All surrogate keys use Snowflake **sequences** (`CREATE SEQUENCE`) rather than identity columns:
- Sequences are compatible with `MERGE` statements (can be used in `WHEN NOT MATCHED THEN INSERT`)
- Sequences survive zero-copy clone environments without collision
- Alternative considered: SHA2 hash surrogate — rejected because hash collisions, though rare, are non-deterministic in multi-source pipelines

---

## 7. Clustering Strategy (Snowflake-specific)

| Table | Cluster Key | Rationale |
|-------|-------------|-----------|
| `FCT_TRANSACTIONS` | `(order_date_sk, client_sk)` | Most queries filter by date range and/or client |
| `FCT_ORDER_ITEMS` | `(order_date_sk, client_sk)` | Same filter patterns |
| `DIM_CUSTOMER` | `(client_id, is_current)` | SCD2 queries almost always filter `is_current=TRUE` |
| `DIM_PRODUCT` | `(client_id, is_current)` | Same |

---

## 8. Lineage Summary

```
LANDING → [DQ / STAGING] → [CANONICAL (Kimball Star)]
   ↓                ↓                    ↓
Raw VARIANT    Cleaned rows          Fact + Dim
  + CSV          + quarantine       with surrogates
  + XML          + DQ flags         + SCD2 history
  + JSON         + normalised       + clustering
```

---

## 9. What Was NOT Modelled and Why

| Candidate | Decision | Reason |
|-----------|----------|--------|
| DIM_GEOGRAPHY | Excluded | No geographic attributes in any source file |
| DIM_ORDER | Excluded | Order attributes (status, channel) fit as degenerate dims in FCT_TRANSACTIONS |
| DIM_TIME (intraday) | Excluded | No time-of-day in any source; `generatedAt` timestamps exist in XML/JSON metadata but not at transaction item level |
| Accumulating snapshot fact | Excluded | Order lifecycle has at most 2 states in the data (PENDING→COMPLETED/CANCELLED); not complex enough to warrant |
| Bridge table (multi-valued dims) | Excluded | No multi-valued dimension relationships in current data; Tags/Metadata stored raw in VARIANT |
