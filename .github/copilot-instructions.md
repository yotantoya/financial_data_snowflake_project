# Financial Data Warehouse — Copilot Instructions

## Project Overview

This is a **production-grade multi-client financial transaction ELT project** on **Snowflake**.
It contains two parallel implementations:

- `sql_only/` — pure Snowflake SQL pipeline (no dbt)
- `dbt_project/` — equivalent dbt-Snowflake pipeline
- `docs/` — EDA findings, canonical data model, architecture & DataOps documentation

**Never suggest Python, external ETL tools, or non-Snowflake-native approaches.
All transformation logic must live inside Snowflake.**

---

## Technology Stack

| Layer | Technology |
|-------|-----------|
| Data warehouse | Snowflake (SQL dialect) |
| dbt adapter | dbt-snowflake 1.8.x |
| Transformation | ELT — raw LANDING preserved, transform inside Snowflake |
| Modelling | Kimball Bus Architecture — Star Schema |
| SCD strategy | Type 2 for DIM_CUSTOMER and DIM_PRODUCT; Type 1 for static dims |
| Surrogate keys | Snowflake SEQUENCES (sql_only) / `dbt_utils.generate_surrogate_key()` (dbt) |
| CI/CD | GitHub Actions + SnowSQL (sql_only) / dbt build (dbt_project) |

---

## Snowflake Architecture

### Databases & Schemas
- `FINANCIAL_DW_DEV` / `FINANCIAL_DW_QA` / `FINANCIAL_DW_PROD`
  - `LANDING` — raw ingest, permanent, 90-day data retention
  - `STAGING` — typed/cleansed transient tables, 14-day retention
  - `PRESENTATION` — Kimball star schema, permanent, 7-day fail-safe
  - `MONITORING` — DQ logs, pipeline health, transient, 30-day retention

### Warehouses
- `INGEST_WH` (XSmall, auto-suspend 60 s) — COPY INTO, Snowpipe
- `TRANSFORM_WH` (Small, 2 clusters, auto-suspend 120 s) — stored procedures, tasks, dbt runs
- `ANALYST_WH` (Small, auto-suspend 60 s) — BI queries, ad-hoc SQL

### Roles (least-privilege)
- `ROLE_LANDING_LOADER` — INSERT on LANDING only
- `ROLE_STAGING_TRANSFORMER` — READ LANDING, WRITE STAGING
- `ROLE_PRESENTATION_LOADER` — READ STAGING, WRITE PRESENTATION
- `ROLE_ANALYST_READ` — SELECT PRESENTATION (PII masked via DDM)
- `ROLE_FINANCE_ANALYST` — SELECT PRESENTATION (payment amounts unmasked)
- `ROLE_ANALYST_PII` — SELECT PRESENTATION (email/name unmasked)
- `ROLE_DEPLOYER` — DDL across all schemas (CI/CD only)

---

## Data Sources & Client IDs

| Client ID | Folder | Formats |
|-----------|--------|---------|
| `CLIENT_A` | `Data to load/` | CSV (customers, orders, products) + XML (7 transaction files) |
| `CLIENT_B` | `Data to load/Client B/` | CSV (customers, orders, products, payments) + JSON (transactions) |

> **BRD-13**: Client B folder/files internally label data as "ClientC". Always map to `CLIENT_B`.

---

## Dimensional Model

```
FCT_TRANSACTIONS  → DIM_DATE, DIM_CUSTOMER (SCD2), DIM_PAYMENT_METHOD, DIM_CHANNEL, DIM_CLIENT
FCT_ORDER_ITEMS   → DIM_PRODUCT (SCD2), DIM_DATE, DIM_CLIENT
                    (linked to FCT_TRANSACTIONS via transaction_id degenerate dim)
```

**Surrogate key sentinels**: unresolvable FK → `-1` (unknown row). Never drop a revenue row (BRD-09).

---

## Business Rules (BRD summary)

| BRD | Rule |
|-----|------|
| BRD-01 | Deduplicate by natural key — keep latest `_loaded_at` |
| BRD-02 | Validate email with regex — flag invalid, do not quarantine |
| BRD-03 | Normalise `loyalty_tier` → `UPPER(TRIM(...))` |
| BRD-04 | Quarantine rows where `customer_id IS NULL` |
| BRD-05 | Normalise `sku` → `UPPER(TRIM(...))` |
| BRD-06 | Quarantine rows where `unit_price < 0`; flag `unit_price = 0` |
| BRD-07 | Negative amount + `order_status = 'REFUNDED'` → `is_refund = TRUE`, accept |
| BRD-08 | Negative amount + non-REFUNDED → quarantine |
| BRD-09 | Unresolvable FK → surrogate key sentinel `-1`; never lose a revenue row |
| BRD-10 | XML `<LastLastName>` → map to `last_name` (schema drift) |
| BRD-11 | XML `<TxnID>` empty string → quarantine |
| BRD-12 | Zero-amount payments → flag `dq_flag = TRUE`, retain |
| BRD-13 | Client B files labelled "ClientC" → accept as `CLIENT_B` |
| BRD-14 | Deduplicate JSON transactions by `txn_id` |
| BRD-15 | Missing `payment_method` → map to `UNKNOWN` |

---

## SQL Coding Standards (sql_only/)

- All keywords **UPPERCASE**; identifiers **UPPERCASE**
- Indent with **4 spaces**; no tabs
- Every script starts with `USE DATABASE`, `USE ROLE`, `USE WAREHOUSE`
- MERGE statements preferred over DELETE+INSERT for idempotency
- Always include `ON_ERROR = CONTINUE` in COPY INTO; log errors to `MONITORING.DQ_VIOLATION_LOG`
- Use `TRY_TO_DATE`, `TRY_TO_NUMBER`, `TRY_TO_TIMESTAMP` — never bare casts on untrusted data
- Stored procedures use Snowflake Scripting (not JavaScript)
- Sequences, not AUTOINCREMENT, for all surrogate keys (MERGE compatibility)
- Add `-- BRD-XX` comments next to every business-rule implementation

---

## dbt Coding Standards (dbt_project/)

- Model file naming: `stg_<client>__<entity>.sql`, `int_<entity>_unified.sql`, `fct_<entity>.sql`, `dim_<entity>.sql`
- Double underscore `__` separates source from entity in staging model names
- Staging → `view`; Intermediate → `ephemeral`; Marts → `table` (dims) or `incremental` (facts)
- Always use `{{ ref() }}` and `{{ source() }}` — never hard-code schema/table names
- `{{ var('unknown_sk') }}` for sentinel surrogate key references
- `{{ var('start_date') }}` / `{{ var('end_date') }}` for date spine bounds
- All mart models must have a `schema.yml` with `not_null` + `unique` on every surrogate key
- Post-hooks: `grant_select_to_analyst(this)` on all mart models; `apply_cluster_keys(this)` on fact tables
- Use `dbt_utils.generate_surrogate_key()` — never SEQUENCE in dbt models
- `generate_schema_name` macro overrides default dbt schema naming (no prefixing)

---

## Security Requirements

- Dynamic Data Masking applied to: `email`, `first_name`, `last_name`, `full_name` (DIM_CUSTOMER), `payment_amount` (FCT_TRANSACTIONS)
- Row Access Policy `CLIENT_ISOLATION_POLICY` on all four core tables: FCT_TRANSACTIONS, FCT_ORDER_ITEMS, DIM_CUSTOMER, DIM_PRODUCT
- Private key auth only in production (`profiles.yml` target: prod); no passwords in committed files
- All secrets via `env_var()` in dbt; via GitHub Actions secrets in CI

---

## Pipeline Execution Order

```
01_ingestion → 02_eda → 03_data_quality → 04_canonical_ddl → 05_transformation → 06_dataops
```

In dbt: `dbt seed → dbt snapshot → dbt run (staging → intermediate → marts) → dbt test`

---

## File Naming Conventions

- `sql_only/` scripts: `NN_<descriptive_name>.sql` (e.g. `03_landing_ddl.sql`)
- dbt models: snake_case, layer prefix + double-underscore client separator for staging
- All instruction files: `.github/instructions/<topic>.instructions.md`
- All prompt files: `.github/prompts/<workflow>.prompt.md`
