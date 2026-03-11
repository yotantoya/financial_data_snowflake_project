---
description: Add a new Business Rule Decision to the full pipeline — staging DQ, tests, and documentation
---

# Add a New Business Rule Decision (BRD)

Use this prompt to consistently propagate a new BRD across all layers of the pipeline.

## Required Inputs

Before running this prompt, confirm:
- **BRD number**: next available (check `copilot-instructions.md` for highest existing BRD)
- **Rule description**: plain English — what is the condition and what action is taken?
- **Affected entity**: customers / products / transactions / payments / orders
- **Affected clients**: CLIENT_A / CLIENT_B / both
- **Action type**: quarantine / flag / normalise / map / accept

## Tasks to Complete

### 1. Staging — sql_only

In `sql_only/03_data_quality/03_sp_load_staging.sql`:
- Add conditional logic with a `-- BRD-XX` comment at the point of enforcement
- If quarantine action: INSERT violating rows into `MONITORING.DQ_VIOLATION_LOG` before filtering
- If flag action: add boolean column `IS_<FLAG_NAME>` and SET logic
- If normalise: wrap with `UPPER(TRIM(...))` or relevant function

### 2. Staging — dbt

In the relevant `models/staging/<client>/stg_<client>__<entity>.sql`:
- Add CASE expression or WHERE clause with a `-- BRD-XX` comment
- If flagging: add a boolean column to the SELECT
- Add or extend the `flagged_rows` CTE if using a two-step pattern

### 3. Tests

**sql_only** — extend `sql_only/03_data_quality/` or add assertion to monitoring queries in `06_dataops/07_monitoring_queries.sql`

**dbt** — in `tests/singular/`:
- Create `test_brd_<nn>_<short_name>.sql` if a custom singular test is warranted
- Or add a `not_null` / `accepted_values` test in the relevant `schema.yml`

### 4. Documentation

- Add a row to the BRD summary table in `.github/copilot-instructions.md`
- Add a row to the BRD table in `docs/architecture.md` (if present)
- Update `docs/eda_findings.md` with any data evidence that motivated the new rule

## Coding Standards

- BRD comment format: `-- BRD-XX: <one-line rule description>`
- Quarantine INSERT must include `CURRENT_TIMESTAMP` and `'BRD-XX'` as the `rule_name`
- Test SQL must use a `HAVING COUNT(*) > 0` pattern so failures are explicit
