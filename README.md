# Financial Data Warehouse — Engineer's Deployment Manual

A production-grade, multi-client financial transaction ELT project on Snowflake.
Two fully parallel implementations are provided: a pure Snowflake SQL pipeline (`sql_only/`) and an equivalent dbt-Snowflake pipeline (`dbt_project/`).

---

## Table of Contents

1. [Project Structure](#1-project-structure)
2. [Architecture Overview](#2-architecture-overview)
3. [Pre-Deployment Checklist](#3-pre-deployment-checklist)
4. [GitHub Actions Secrets](#4-github-actions-secrets)
5. [Deploying sql_only](#5-deploying-sql_only)
6. [Deploying dbt_project](#6-deploying-dbt_project)
7. [CI/CD Pipelines](#7-cicd-pipelines)
8. [Where to Find the Documentation](#8-where-to-find-the-documentation)
9. [How This Project Was Built](#9-how-this-project-was-built)

---

## 1. Project Structure

```
exercises/
├── README.md                          ← you are here
├── instructions.md                    ← original project brief (source of truth for BRDs)
├── Data to load/                      ← raw source files (CSV, XML, JSON)
│   ├── Customer.csv
│   ├── Orders.csv
│   ├── Products.csv
│   ├── ClientA_Transactions_1-7.xml
│   └── Client B/
│       ├── Customer.CSV
│       ├── Order.csv
│       ├── Product.csv
│       ├── Payments.csv
│       └── transactions.json
│
├── sql_only/                          ← pure Snowflake SQL pipeline
│   ├── 01_ingestion/
│   ├── 02_eda/
│   ├── 03_data_quality/
│   ├── 04_canonical_ddl/
│   ├── 05_transformation/
│   ├── 06_dataops/
│   ├── .github/workflows/sql_ci.yml
│   └── .sqlfluff
│
├── dbt_project/                       ← dbt-Snowflake pipeline
│   ├── models/
│   │   ├── staging/
│   │   ├── intermediate/
│   │   └── marts/
│   ├── snapshots/
│   ├── seeds/
│   ├── tests/
│   ├── macros/
│   ├── analyses/
│   ├── exposures.yml
│   ├── dbt_project.yml
│   ├── profiles.yml
│   ├── packages.yml
│   └── .github/workflows/dbt_ci.yml
│
├── docs/                              ← human-readable documentation
│   ├── eda_findings.md
│   ├── canonical_data_model.md
│   └── architecture_and_dataops.md
│
└── .github/
    ├── copilot-instructions.md        ← Copilot workspace context
    ├── instructions/                  ← file-scoped Copilot instructions
    └── prompts/                       ← reusable Copilot prompt workflows
```

---

## 2. Architecture Overview

```
Clients  →  LANDING (raw)  →  STAGING (typed/cleansed)  →  PRESENTATION (Kimball star)
                                                                     ↑
                                                            MONITORING (DQ logs)
```

### Databases

| Database | Purpose |
|----------|---------|
| `FINANCIAL_DW_DEV` | Developer sandbox |
| `FINANCIAL_DW_QA` | CI/CD validation target |
| `FINANCIAL_DW_PROD` | Production |

### Schemas per database

| Schema | Retention | Table type | Purpose |
|--------|-----------|------------|---------|
| `LANDING` | 90 days | Permanent | Raw ingest — never transformed in place |
| `STAGING` | 14 days | Transient | Typed, cleansed, quarantine-filtered |
| `PRESENTATION` | 7-day fail-safe | Permanent | Kimball star schema |
| `MONITORING` | 30 days | Transient | DQ violation log, pipeline health |

### Dimensional model

```
FCT_TRANSACTIONS  →  DIM_DATE, DIM_CUSTOMER (SCD2), DIM_PAYMENT_METHOD,
                     DIM_CHANNEL, DIM_CLIENT

FCT_ORDER_ITEMS   →  DIM_PRODUCT (SCD2), DIM_DATE, DIM_CLIENT
                     (linked to FCT_TRANSACTIONS via transaction_id)
```

---

## 3. Pre-Deployment Checklist

Complete every item before running either pipeline for the first time.

### 3.1 Snowflake account setup

- [ ] Snowflake account provisioned (Business Critical or higher recommended for DDM)
- [ ] Account identifier noted — format: `<org>-<account>` or `<locator>.<region>.<cloud>`
- [ ] Three databases created: `FINANCIAL_DW_DEV`, `FINANCIAL_DW_QA`, `FINANCIAL_DW_PROD`
- [ ] Run `sql_only/01_ingestion/00_environments.sql` to create all schemas, warehouses, and roles

### 3.2 Snowflake users and key-pair auth (production)

Generate an RSA key pair for the CI/CD service account used in production and QA:

```bash
# Generate 2048-bit private key (no passphrase for CI use)
openssl genrsa 2048 | openssl pkcs8 -topk8 -nocrypt -out snowflake_rsa_key.p8

# Extract the public key
openssl rsa -in snowflake_rsa_key.p8 -pubout -out snowflake_rsa_key.pub
```

Assign the public key to the Snowflake CI user:

```sql
USE ROLE ACCOUNTADMIN;
ALTER USER <CI_USER> SET RSA_PUBLIC_KEY='<contents of snowflake_rsa_key.pub, header/footer stripped>';
```

> **Security note:** The private key (`snowflake_rsa_key.p8`) must only exist in GitHub Actions secrets. Never commit it to the repository.

### 3.3 Snowflake users required

| User | Auth | Role | Used by |
|------|------|------|---------|
| `SNOWFLAKE_CI_USER` | Password (QA deploy) | `ROLE_DEPLOYER` | sql_only QA job |
| `SNOWFLAKE_CI_USER` | RSA key-pair | `ROLE_DEPLOYER` | dbt CI job |
| `SNOWFLAKE_PROD_USER` | RSA key-pair | `ROLE_DEPLOYER` | dbt PROD deploy |
| Developer user | Password or SSO | `ROLE_DEPLOYER` | Local `dbt debug` |

### 3.4 Source files

Upload raw source files to your Snowflake internal or S3/Azure/GCS stage before running the COPY INTO scripts. The expected file paths are defined in `sql_only/01_ingestion/02_stages.sql`.

### 3.5 Local environment for dbt

```bash
pip install dbt-snowflake==1.8.*

cd dbt_project
dbt deps        # installs dbt_utils and dbt_expectations from packages.yml

# Set required environment variables (dev target uses password auth)
export SNOWFLAKE_ACCOUNT=<account_identifier>
export SNOWFLAKE_USER=<your_user>
export SNOWFLAKE_PASSWORD=<your_password>

dbt debug       # verify connection
```

### 3.6 Local environment for sql_only

Install SnowSQL:

```bash
# Linux
curl -O https://sfc-repo.snowflakecomputing.com/snowsql/bootstrap/1.2/linux_x86_64/snowsql-1.2.24-linux_x86_64.bash
bash snowsql-1.2.24-linux_x86_64.bash
```

---

## 4. GitHub Actions Secrets

Configure these secrets in **Settings → Secrets and variables → Actions** on the repository.

### 4.1 Secrets required by both pipelines

| Secret name | Description | Where used |
|-------------|-------------|------------|
| `SNOWFLAKE_ACCOUNT` | Snowflake account identifier (e.g. `xy12345.us-east-1`) | All workflows |
| `SNOWFLAKE_CI_USER` | Service account username for CI runs | Both workflows |
| `SNOWFLAKE_PRIVATE_KEY` | Full contents of `snowflake_rsa_key.p8` (including `-----BEGIN...` lines) | dbt CI, sql_only PROD |
| `SLACK_WEBHOOK_URL` | Incoming webhook URL for failure notifications | Both PROD jobs |

### 4.2 Secrets required by sql_only only

| Secret name | Description | Where used |
|-------------|-------------|------------|
| `SNOWFLAKE_CI_PASSWORD` | Password for `SNOWFLAKE_CI_USER` — QA deploys only | `sql_ci.yml` deploy-qa job |

> QA uses password auth; PROD uses key-pair auth. This matches the `sql_ci.yml` job split.

### 4.3 Secrets required by dbt only

| Secret name | Description | Where used |
|-------------|-------------|------------|
| `SNOWFLAKE_PROD_USER` | Dedicated production service account username | `dbt_ci.yml` dbt-prod-deploy job |

### 4.4 Optional: GitHub Environment protection

Create a `production` environment in **Settings → Environments** and add required reviewers. The dbt `dbt-prod-deploy` job references `environment: production` — without this setting it will still run, but adding reviewers adds a mandatory approval gate before any production deploy.

---

## 5. Deploying sql_only

Scripts must be executed in strict numeric order. Each folder is a pipeline stage.

### 5.1 Manual first-time full deploy

Run each script against `FINANCIAL_DW_DEV` first to validate, then against `FINANCIAL_DW_PROD`.

```bash
# Every script sets its own USE DATABASE / USE ROLE / USE WAREHOUSE at the top.
# Use --dbname to override the target database at the command line.

snowsql --accountname $SNOWFLAKE_ACCOUNT \
        --username    $SNOWFLAKE_USER \
        --dbname      FINANCIAL_DW_DEV \
        --filename    sql_only/01_ingestion/00_environments.sql

# Repeat for each script in order:
```

### 5.2 Execution order

| Order | Folder | What it does |
|-------|--------|-------------|
| 1 | `01_ingestion/` | Creates databases, schemas, warehouses, file formats, stages, LANDING DDL, COPY INTO, Snowpipe |
| 2 | `02_eda/` | Exploratory queries — run once, read-only, used to validate raw data |
| 3 | `03_data_quality/` | QUARANTINE DDL, STAGING DDL, stored procedure `SP_LOAD_STAGING` |
| 4 | `04_canonical_ddl/` | Sequences, DIM_DATE, static dims, DIM_CUSTOMER, DIM_PRODUCT, FCT tables |
| 5 | `05_transformation/` | MERGE-based loads into all dims and facts |
| 6 | `06_dataops/` | RBAC, masking policies, row access policies, tasks, streams, resource monitors, monitoring queries |

> `02_eda/` scripts are safe to skip in production — they are SELECT-only and exist as an audit trail of the data profiling decisions.

### 5.3 Re-running after changes

All scripts are idempotent (`CREATE OR REPLACE`, `MERGE`, `ALTER ... IF NOT EXISTS`). They are safe to re-run. The CI/CD pipeline does this automatically for every merge to `main`.

### 5.4 Calling the staging stored procedure

After initial deploy, load staging from LANDING:

```sql
USE DATABASE FINANCIAL_DW_DEV;
USE SCHEMA STAGING;
CALL SP_LOAD_STAGING('CLIENT_A');
CALL SP_LOAD_STAGING('CLIENT_B');
```

---

## 6. Deploying dbt_project

### 6.1 First-time full run (dev)

```bash
cd dbt_project

dbt seed                    # load dim_client, dim_payment_method, dim_channel CSVs
dbt snapshot                # run SCD2 snapshots for DIM_CUSTOMER and DIM_PRODUCT
dbt run                     # staging → intermediate → marts
dbt test                    # all schema + singular + generic tests
dbt source freshness        # verify LANDING tables were loaded recently
```

### 6.2 Run order detail

| Command | What runs | Target schema |
|---------|-----------|---------------|
| `dbt seed` | `seeds/*.csv` → `PRESENTATION` static dims | PRESENTATION |
| `dbt snapshot` | `snap_dim_customer`, `snap_dim_product` | dbt snapshots schema |
| `dbt run --select staging` | 9 staging views | STAGING |
| `dbt run --select intermediate` | 3 ephemeral models (no DDL created) | — |
| `dbt run --select marts` | 2 fact tables (incremental) + 3 dimension tables | PRESENTATION |
| `dbt test` | All schema.yml tests + 5 singular + 2 generic tests | — |

### 6.3 Running against a specific target

```bash
dbt run --target prod       # uses FINANCIAL_DW_PROD; requires SNOWFLAKE_PROD_USER + private key
dbt run --target ci         # uses FINANCIAL_DW_QA; requires SNOWFLAKE_CI_USER + private key
dbt run --target dev        # default; uses FINANCIAL_DW_DEV; password auth
```

### 6.4 Incremental fact models

`fct_transactions` and `fct_order_items` use the `incremental` materialisation. On first run they build the full table. On subsequent runs they process only new rows. To force a full refresh:

```bash
dbt run --full-refresh --select fct_transactions fct_order_items
```

### 6.5 Running analyses (ad-hoc queries)

The `analyses/` folder contains SQL queries compiled by dbt but not materialised. To compile and review:

```bash
dbt compile --select analyses/revenue_by_client_month
# Find compiled SQL in: dbt_project/target/compiled/financial_dw/analyses/
```

---

## 7. CI/CD Pipelines

### 7.1 sql_only pipeline (`sql_only/.github/workflows/sql_ci.yml`)

Triggers on any PR or push to `main` that touches `sql_only/**`.

| Job | Trigger | What happens |
|-----|---------|-------------|
| `sql-lint` | All PRs and pushes | sqlfluff lints all `sql_only/**` files with Snowflake dialect |
| `deploy-qa` | PRs only | Detects which `sql_only/` folders changed; runs those scripts against `FINANCIAL_DW_QA`; posts result comment to PR |
| `deploy-prod` | Merge to `main` | Runs all folders in strict numeric order against `FINANCIAL_DW_PROD` using key-pair auth; sends Slack alert on failure |

### 7.2 dbt pipeline (`dbt_project/.github/workflows/dbt_ci.yml`)

Triggers on any PR or push to `main` that touches `dbt_project/**`.

| Job | Trigger | What happens |
|-----|---------|-------------|
| `dbt-ci` | PRs only | Slim CI: downloads the last `manifest.json` from `main`, builds only `state:modified+` models, runs tests and source freshness against `FINANCIAL_DW_QA` |
| `dbt-prod-deploy` | Merge to `main` | Full `dbt seed → snapshot → run → test → source freshness` against `FINANCIAL_DW_PROD`; uploads new manifest artifact; sends Slack alert on failure |

### 7.3 Slim CI explained

The dbt PR job downloads the `manifest.json` artifact saved by the last successful `main` deploy. If no artifact exists yet (first run), it falls back to a full build. This means PRs only rebuild and test models that actually changed, keeping CI fast.

### 7.4 Branching strategy

```
main          ← production; protected; deploys to PROD on merge
develop       ← integration branch; PRs deploy to QA
feature/*     ← individual work; PRs target develop
hotfix/*      ← urgent fixes; PRs target main directly
```

---

## 8. Where to Find the Documentation

| Document | Location | Contents |
|----------|----------|----------|
| Project brief and all BRDs | `instructions.md` | Original requirements, 15 business rules, client data inventory |
| EDA findings | `docs/eda_findings.md` | Per-client anomaly catalog, SQL evidence, BRD decisions |
| Dimensional model | `docs/canonical_data_model.md` | Kimball star schema design, SCD2 rationale, FK resolution strategy |
| Architecture and DataOps | `docs/architecture_and_dataops.md` | Snowflake DB/schema/warehouse design, RBAC model, masking policies, task graph |
| Copilot workspace context | `.github/copilot-instructions.md` | Always-on AI assistant context: full stack, all BRDs, coding standards |
| SQL coding standards | `.github/instructions/sql_snowflake.instructions.md` | Applied automatically to every `sql_only/**/*.sql` file in Copilot |
| dbt model standards | `.github/instructions/dbt_models.instructions.md` | Applied automatically to every `dbt_project/models/**/*.sql` file |
| dbt YAML standards | `.github/instructions/dbt_yaml.instructions.md` | Applied automatically to every `dbt_project/**/*.yml` file |
| Markdown standards | `.github/instructions/docs_markdown.instructions.md` | Applied automatically to `docs/`, `README.md`, and `instructions.md` |
| Reusable workflows | `.github/prompts/` | Copilot slash-command prompts for adding clients, BRDs, models, migrations |

---

## 9. How This Project Was Built

This project was built entirely using **GitHub Copilot in agent mode**, guided step-by-step by the author through every design and implementation decision. It is a deliberate demonstration that a production-grade data warehouse — one that would normally take a team several weeks — can be scaffolded precisely and correctly when a human engineer combines domain expertise with AI-assisted code generation.

### The author's role

The author wrote `instructions.md` — a comprehensive project brief containing the full business context: client data inventory, Snowflake architecture design, the Kimball dimensional model, 15 explicit Business Rule Decisions (BRDs), RBAC policy, security requirements, and coding standards. This document served as the single source of truth from which every file in the project was derived.

The author guided Copilot through the pipeline in strict logical order, validated each output, caught gaps (such as the missing sql_only CI/CD), and made all architectural decisions. Copilot's role was accurate code generation within the constraints and conventions defined by the author.

### Build sequence

| Phase | What was built | How |
|-------|---------------|-----|
| 1 | EDA of raw source files (CSV, XML, JSON) | Author described anomalies; Copilot generated EDA SQL and anomaly catalog |
| 2 | `sql_only/01_ingestion` — LANDING layer | Author defined schema, stage paths, Snowpipe config |
| 3 | `sql_only/02_eda` — EDA scripts | Generated from anomaly catalog; author reviewed BRD mappings |
| 4 | `sql_only/03_data_quality` — STAGING + SP | Author specified quarantine vs flag logic per BRD |
| 5 | `sql_only/04_canonical_ddl` — sequences, dims, facts | Author defined Kimball model; Copilot generated DDL with SCD2 and sequences |
| 6 | `sql_only/05_transformation` — MERGE loads | Author confirmed SCD2 MERGE pattern and sentinel key strategy |
| 7 | `sql_only/06_dataops` — RBAC, masking, tasks, streams | Author specified least-privilege roles and DDM column list |
| 8 | `sql_only/.github/` — CI/CD | Author noticed dbt had CI but sql_only did not; requested parity |
| 9 | `dbt_project/` skeleton | Author specified dbt-snowflake 1.8.x, profiles, variable conventions |
| 10 | dbt staging models | Author confirmed double-underscore naming and source() patterns |
| 11 | dbt intermediate models | Author confirmed ephemeral materialisation and UNION ALL pattern |
| 12 | dbt mart models (dims, facts, seeds, snapshots) | Author confirmed post-hook requirements, incremental strategy |
| 13 | dbt tests, macros, analyses, exposures | Author confirmed singular test patterns and exposure metadata |
| 14 | `dbt_project/.github/` — CI/CD with slim CI | Author confirmed slim CI manifest pattern |
| 15 | `docs/` — EDA findings, model, architecture | Author confirmed three-document structure |
| 16 | `.github/copilot-instructions.md` + instructions files | Author requested Copilot best-practices refactor of `instructions.md` |
| 17 | `.github/prompts/` — reusable prompt workflows | Author confirmed four workflow prompts as natural completion |

### Key architectural decisions (all made by the author)

- **ELT over ETL** — all transformation logic lives inside Snowflake; no external orchestrator
- **Two parallel pipelines** — sql_only for Snowflake-native portability; dbt for maintainability and testing
- **Sequences over AUTOINCREMENT** — required for MERGE-compatible surrogate key generation in sql_only
- **`dbt_utils.generate_surrogate_key()`** — deterministic surrogate keys in dbt; no sequences needed
- **Sentinel key `-1`** (unknown row) for every unresolvable FK — revenue rows are never dropped (BRD-09)
- **SCD Type 2** for DIM_CUSTOMER and DIM_PRODUCT; Type 1 for static reference dims
- **Dynamic Data Masking** on PII columns with role-based unmasking (`ROLE_ANALYST_PII`, `ROLE_FINANCE_ANALYST`)
- **Row Access Policy** `CLIENT_ISOLATION_POLICY` on all four core tables — clients never see each other's data
- **Key-pair auth** in production; password auth in dev only — no credentials committed to the repository
- **`generate_schema_name` macro** overrides dbt's default schema-prefixing behaviour to match the Snowflake schema layout

### Copilot instruction architecture

After the project was complete, the author requested that `instructions.md` be refactored into the proper GitHub Copilot custom instructions structure, following VS Code best practices:

```
.github/
├── copilot-instructions.md              ← always included in every Copilot chat
└── instructions/
    ├── sql_snowflake.instructions.md    ← auto-applied to sql_only/**/*.sql
    ├── dbt_models.instructions.md      ← auto-applied to dbt_project/models/**/*.sql
    ├── dbt_yaml.instructions.md        ← auto-applied to dbt_project/**/*.yml
    └── docs_markdown.instructions.md   ← auto-applied to docs/ and README files
```

This means any engineer opening the repository in VS Code with Copilot enabled immediately gets full project context, correct coding conventions per file type, and reusable prompt workflows — with zero manual setup.
