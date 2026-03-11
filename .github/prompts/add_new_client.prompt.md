---
description: Add a new data source client to both the sql_only and dbt pipelines
---

# Add a New Client Data Source

Use this prompt to scaffold all required files when onboarding a new client into the financial data warehouse.

## Required Inputs

Before running this prompt, confirm:
- **New client ID**: (e.g. `CLIENT_C`) — must be UPPER_SNAKE_CASE
- **Source formats**: CSV / XML / JSON (which entities in which format?)
- **Entities available**: customers, orders, products, transactions, payments?
- **Any known anomalies** in the source data

## Tasks to Complete

### 1. sql_only pipeline

**01_ingestion/**
- Add LANDING DDL table(s) for the new client to `03_landing_ddl.sql`
- Add COPY INTO statement(s) to `04_copy_into.sql`
- Add Snowpipe definition(s) to `05_snowpipe.sql`

**02_eda/**
- Create `04_eda_<client_lower>_<format>.sql` with EDA queries following the same pattern as existing EDA files
- Label queries `[EDA-<CLIENT>-<ENTITY>-01]` etc.

**03_data_quality/**
- Add QUARANTINE table(s) to `01_quarantine_and_dq_log_ddl.sql`
- Add STG_ table(s) to `02_staging_ddl.sql`
- Extend `03_sp_load_staging.sql` with a new SP or extend existing SPs to handle the new client

**05_transformation/**
- Extend dim and fact MERGE scripts to include the new client's data

**06_dataops/**
- Add RBAC grants for the new client's LANDING tables in `01_rbac.sql`
- Add Streams for new LANDING tables in `05_streams.sql`

### 2. dbt pipeline

**models/staging/<client_lower>/**
- Create `stg_<client_lower>__customers.sql`, `stg_<client_lower>__orders.sql`, etc.
- Create `schema.yml` with all column tests
- Add new source to `models/staging/sources.yml`

**models/intermediate/**
- Extend UNION CTEs in `int_customers_unified.sql`, `int_products_unified.sql`, `int_transactions_unified.sql`

**seeds/**
- Add new row to `dim_client.csv`

### 3. Documentation
- Add new client to the source table in `docs/eda_findings.md`
- Document any new BRDs discovered during EDA

## Coding Standards
Follow [sql_snowflake.instructions.md](../instructions/sql_snowflake.instructions.md) for sql_only files.
Follow [dbt_models.instructions.md](../instructions/dbt_models.instructions.md) for dbt files.
