---
description: dbt model conventions, Jinja patterns, and schema.yml standards for all dbt models
applyTo: "dbt_project/models/**/*.sql"
---

# dbt Model Conventions

## Materializations by Layer
| Layer | Folder | Materialization | Schema |
|-------|--------|----------------|--------|
| Staging | `models/staging/` | `view` | `STAGING` |
| Intermediate | `models/intermediate/` | `ephemeral` | _(no physical object)_ |
| Dimensions | `models/marts/dimensions/` | `table` | `PRESENTATION` |
| Facts | `models/marts/facts/` | `incremental` (merge) | `PRESENTATION` |

## File Naming
- Staging: `stg_<client>__<entity>.sql` (double underscore separates client from entity)
- Intermediate: `int_<entity>_unified.sql`
- Dimensions: `dim_<entity>.sql`
- Facts: `fct_<entity>.sql`
- Never abbreviate client names — use `client_a` and `client_b` in full

## Ref & Source Usage
- Always `{{ ref('model_name') }}` for model-to-model references — never hard-code schema.table
- Always `{{ source('source_name', 'TABLE_NAME') }}` for LANDING tables
- Never hard-code database or schema names in SQL

## Variables
- `{{ var('unknown_sk') }}` — sentinel surrogate key for unresolvable FKs (value: -1)
- `{{ var('start_date') }}` / `{{ var('end_date') }}` — date spine bounds
- `{{ var('client_a_id') }}` / `{{ var('client_b_id') }}` — canonical client ID strings

## Jinja Patterns
- Use `{% if is_incremental() %}` guards for incremental models — always filter on `_loaded_at`
- Use `{{ dbt_utils.generate_surrogate_key([...]) }}` for all surrogate keys — never SEQUENCE
- `{{ dbt_utils.date_spine(...) }}` for date dimension generation

## Incremental Facts
```sql
{% if is_incremental() %}
where _loaded_at > (select max(_loaded_at) from {{ this }})
{% endif %}
```
- unique_key must be a list for composite keys: `unique_key = ['transaction_id', 'client_sk']`
- Always set `on_schema_change = 'sync_all_columns'`

## SCD2 Snapshots
- Snapshots live in `snapshots/` not `models/`
- Always use `strategy = 'check'` with explicit `check_cols` list
- Set `invalidate_hard_deletes = true`
- Snapshot file naming: `snap_<dim_name>.sql`

## Post-hooks (always on mart models)
```sql
post-hook:
  - "{{ grant_select_to_analyst(this) }}"   # all dims and facts
  - "{{ apply_cluster_keys(this) }}"        # fact tables only
```

## BRD Annotations
Add a comment next to every business-rule implementation:
```sql
-- BRD-02: validate email with regex; flag invalid but do not quarantine
```
