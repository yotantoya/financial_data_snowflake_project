---
description: Coding conventions for all Snowflake SQL files in this project
applyTo: "sql_only/**/*.sql"
---

# Snowflake SQL Coding Conventions

## Keywords & Identifiers
- All SQL keywords **UPPERCASE** (SELECT, FROM, WHERE, MERGE, INSERT, etc.)
- All Snowflake object identifiers **UPPERCASE** (table names, column names, schema names)
- Use double-quotes only when an identifier contains special characters (avoid when possible)

## Indentation & Formatting
- 4-space indentation; no tabs
- Opening parenthesis on same line; closing on its own line
- Commas at the **start** of each new column line in SELECT lists:
  ```sql
  SELECT
      customer_id
      ,email
      ,loyalty_tier
  FROM LANDING.CLIENT_A_CUSTOMERS
  ```
- One clause per line (SELECT / FROM / WHERE / GROUP BY / ORDER BY / HAVING)

## Script Header
Every SQL script must begin with:
```sql
USE DATABASE <database>;
USE ROLE <role>;
USE WAREHOUSE <warehouse>;
```

## DML Patterns
- Prefer MERGE over DELETE+INSERT for idempotency
- Always use `TRY_TO_DATE()`, `TRY_TO_NUMBER()`, `TRY_TO_TIMESTAMP()` — never bare CAST on landing data
- Include `ON_ERROR = CONTINUE` in all COPY INTO statements
- Include `FORCE = FALSE` and `PURGE = FALSE` in all COPY INTO statements

## Data Quality
- Log every violation to `MONITORING.DQ_VIOLATION_LOG`
- Add `-- BRD-XX: <description>` comment next to every business rule implementation
- Every QUARANTINE INSERT must capture: `original_row_text`, `dq_rule_violated`, `_loaded_at`

## Stored Procedures
- Use Snowflake Scripting (DECLARE / BEGIN / END blocks) — not JavaScript
- Accept a `p_batch_id VARCHAR` parameter for lineage tracking
- Return a result string summarising rows processed / quarantined

## Surrogate Keys
- Use Snowflake SEQUENCES (not AUTOINCREMENT) for all surrogate keys
- Required for MERGE INSERT branch compatibility
- Sequence names: `SEQ_<DIM_OR_FCT>_SK` (e.g. `SEQ_CUSTOMER_SK`)

## Comments
- Section headers use: `-- ===` divider lines
- Sub-section headers: `-- ---` divider lines
- Inline comments explain the *why*, not the *what*
