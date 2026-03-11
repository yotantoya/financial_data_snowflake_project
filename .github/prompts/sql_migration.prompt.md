---
description: Generate a numbered sql_only migration script following project file and SQL conventions
---

# Generate a sql_only Migration Script

Use this prompt to create a properly structured, idempotent migration script for the sql_only pipeline.

## Required Inputs

Before running this prompt, confirm:
- **Pipeline stage** (01–06): which folder does this change belong to?
- **Script number**: next available NN in the target folder
- **Descriptive name**: snake_case (e.g. `add_channel_column_to_fct_transactions`)
- **Change type**: DDL (ALTER/CREATE) / DML (MERGE/INSERT/UPDATE) / RBAC / DataOps
- **Target database/schema/table**: fully qualified names
- **Rollback strategy**: what is the reverse of this change?

## Script Template

Every migration script must follow this header and style:

```sql
-- =============================================================================
-- Script  : NN_<descriptive_name>.sql
-- Stage   : <01_ingestion | 02_eda | 03_data_quality | 04_canonical_ddl |
--            05_transformation | 06_dataops>
-- Purpose : <one-line description>
-- Author  : <GitHub handle>
-- Created : <YYYY-MM-DD>
-- BRDs    : <BRD-XX, BRD-YY or N/A>
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;   -- parameterise per environment
USE SCHEMA   <TARGET_SCHEMA>;
USE ROLE     ROLE_DEPLOYER;
USE WAREHOUSE TRANSFORM_WH;

-- ---------------------------------------------------------------------------
-- PRE-CONDITIONS (optional): verify state before applying change
-- ---------------------------------------------------------------------------
-- SELECT COUNT(*) FROM <table>;

-- ---------------------------------------------------------------------------
-- CHANGE
-- ---------------------------------------------------------------------------
<SQL body here>

-- ---------------------------------------------------------------------------
-- VERIFICATION
-- ---------------------------------------------------------------------------
-- SELECT <columns> FROM <table> LIMIT 10;
```

## DDL Rules

- Use `CREATE OR REPLACE` for new objects or `ALTER TABLE ... ADD COLUMN IF NOT EXISTS`
- New dimension columns: include default value so existing rows are not NULL
- New fact columns: backfill via MERGE or UPDATE before enabling NOT NULL constraint
- Never use `DROP TABLE` — use `RENAME TO` + `CREATE` + validate + drop old table in a separate script

## DML / MERGE Rules

- MERGE preferred over DELETE + INSERT (idempotency)
- Always include a `WHEN NOT MATCHED THEN INSERT` and `WHEN MATCHED THEN UPDATE` clause
- Log DQ violations to `MONITORING.DQ_VIOLATION_LOG` inside the MERGE or following CTE
- Use `TRY_TO_DATE`, `TRY_TO_NUMBER`, `TRY_TO_TIMESTAMP` — never bare casts

## RBAC Rules

- Wrap GRANT statements in a transaction if possible
- Document the role and privilege being granted in a comment above the GRANT
- Never GRANT TO `ACCOUNTADMIN` or `SYSADMIN` — use least-privilege roles

## Naming Convention

```
sql_only/
└── <NN>_<stage_name>/
    └── <NN>_<descriptive_name>.sql
```

Example: `sql_only/05_transformation/05_backfill_channel_sk.sql`

## CI/CD Checklist

Before committing, verify:
- [ ] Script is idempotent (safe to re-run)
- [ ] All identifiers are UPPERCASE
- [ ] All keywords are UPPERCASE
- [ ] BRD comments added where relevant (`-- BRD-XX`)
- [ ] Passes sqlfluff: `sqlfluff lint --dialect snowflake <file>`
- [ ] Rollback script documented or noted in PR description
