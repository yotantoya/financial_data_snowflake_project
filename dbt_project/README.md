# financial_dw — dbt Project

Production-grade dbt project implementing a Kimball star-schema data warehouse on Snowflake for multi-client financial transaction data.

---

## Project Structure

```
dbt_project/
├── dbt_project.yml          # project config, model materializations, variables
├── profiles.yml             # Snowflake connection profiles (dev / ci / prod)
├── packages.yml             # dbt-utils, dbt-expectations, dbt_date, audit_helper
│
├── models/
│   ├── staging/             # 1-to-1 source casts; materialized as views
│   │   ├── client_a/
│   │   └── client_b/
│   ├── intermediate/        # business unification; materialized as ephemeral
│   └── marts/
│       ├── dimensions/      # SCD2 dims (snapshot-driven) + static dims
│       └── facts/           # FCT_TRANSACTIONS, FCT_ORDER_ITEMS (incremental)
│
├── snapshots/               # dbt snapshot definitions for SCD2 dims
├── seeds/                   # static reference CSVs (payment methods, channels, clients)
├── macros/                  # reusable Jinja macros
├── tests/
│   ├── generic/             # reusable generic test definitions
│   └── singular/            # one-off assertion SQL tests
├── analyses/                # ad-hoc SQL analyses (not materialised)
└── .github/
    └── workflows/
        └── dbt_ci.yml       # CI/CD pipeline
```

---

## Data Sources

| Client | Formats | Entities |
|--------|---------|----------|
| Client A | CSV + XML (7 files) | Customers, Orders, Products, Transactions |
| Client B | CSV + JSON | Customers, Orders, Products, Payments, Transactions |

Raw data lands in Snowflake `LANDING` schema (via COPY INTO / Snowpipe). This dbt project reads from `LANDING` and produces the `PRESENTATION` dimensional model.

---

## Dimensional Model (Kimball Star Schema)

```
FCT_TRANSACTIONS ──▶ DIM_DATE
                ──▶ DIM_CUSTOMER   (SCD2)
                ──▶ DIM_PAYMENT_METHOD
                ──▶ DIM_CHANNEL
                ──▶ DIM_CLIENT

FCT_ORDER_ITEMS ──▶ FCT_TRANSACTIONS (transaction_id degenerate)
               ──▶ DIM_PRODUCT      (SCD2)
               ──▶ DIM_DATE
               ──▶ DIM_CLIENT
```

---

## Quick Start

### 1. Install dbt (Snowflake adapter)

```bash
pip install dbt-snowflake
```

### 2. Configure credentials

Copy `profiles.yml` to `~/.dbt/profiles.yml` and set environment variables:

```bash
export SNOWFLAKE_ACCOUNT="xy12345.us-east-1"
export SNOWFLAKE_USER="dbt_dev_user"
export SNOWFLAKE_PASSWORD="<secret>"
```

### 3. Install packages

```bash
cd dbt_project
dbt deps
```

### 4. Validate connection

```bash
dbt debug
```

### 5. Run the full pipeline

```bash
dbt seed           # load static reference tables
dbt snapshot       # run SCD2 snapshots for DIM_CUSTOMER, DIM_PRODUCT
dbt run            # build staging views + intermediate + mart tables
dbt test           # run all generic + singular tests
```

### 6. Run incrementally (daily batch)

```bash
dbt run  --select state:modified+   # only models that changed or depend on changes
dbt test --select state:modified+
```

---

## Key Design Decisions

| Decision | Choice | Rationale |
|----------|--------|-----------|
| Staging materialization | `view` | Zero storage cost; always reflects latest LANDING data |
| Intermediate materialization | `ephemeral` | No physical table; inlined into downstream queries |
| Mart facts materialization | `incremental` (merge) | Idempotent reruns; avoids full table scans |
| SCD2 approach | `dbt snapshot` | Built-in hash comparison; audit columns included automatically |
| Surrogate keys | `dbt_utils.generate_surrogate_key()` | Deterministic; no sequence dependency across envs |
| Unknown sentinels | SQL `COALESCE(..., {{ var("unknown_sk") }})` | Never lose a revenue row to unresolvable FK |

---

## Business Rule Decisions (cross-reference with docs/eda_findings.md)

| BRD | Rule |
|-----|------|
| BRD-01 | Deduplicate by `customer_id` — keep latest by `_loaded_at` |
| BRD-02 | Validate email with regex — flag invalid, do not quarantine |
| BRD-03 | Normalise `loyalty_tier` to `UPPER(TRIM(...))` |
| BRD-04 | Quarantine customers with `customer_id IS NULL` |
| BRD-05 | Normalise products `sku` to `UPPER(TRIM(...))` |
| BRD-06 | Quarantine products with `unit_price < 0` |
| BRD-07 | Accept negative amounts when `order_status = 'REFUNDED'` → `is_refund = TRUE` |
| BRD-08 | Quarantine negative amounts when `order_status != 'REFUNDED'` |
| BRD-09 | Unresolvable FK → sentinel surrogate key `-1` |
| BRD-10 | XML `<LastLastName>` → map to `last_name` (schema drift) |
| BRD-11 | XML `<TxnID>` empty string → quarantine |
| BRD-12 | Zero-amount payments → flag `dq_flag = TRUE`, retain |
| BRD-13 | Client B folder header says "ClientC" → accept as CLIENT_B |
| BRD-14 | Deduplicate JSON transactions by `txn_id` |
| BRD-15 | Missing `payment_method` → map to `UNKNOWN` DIM_PAYMENT_METHOD row |

---

## CI/CD

See `.github/workflows/dbt_ci.yml`. On every PR:
1. `dbt deps`
2. `dbt compile`
3. `dbt build --select state:modified+` (against QA database, slim CI)
4. `dbt source freshness`

---

## Testing Strategy

| Layer | Test type | Examples |
|-------|-----------|---------|
| Staging | `not_null`, `unique` | `stg_client_a__customers.customer_id` |
| Staging | `dbt_expectations` | `expect_column_values_to_match_regex` for email |
| Intermediate | `relationships` | unified customer_id → staging source |
| Marts | `not_null`, `unique` | all surrogate keys |
| Marts | Singular | `test_fct_no_future_dates.sql`, `test_scd2_no_gap.sql` |
| Marts | `accepted_values` | `loyalty_tier` in (BRONZE, SILVER, GOLD, PLATINUM) |
