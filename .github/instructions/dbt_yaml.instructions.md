---
description: Schema YAML conventions for dbt schema.yml, sources.yml, seeds/schema.yml, and exposures.yml
applyTo: "dbt_project/**/*.yml"
---

# dbt YAML Conventions

## schema.yml Structure (per model)
Every model in `models/marts/` must have a `schema.yml` entry with:
- `description` on the model
- `not_null` test on every surrogate key column
- `unique` test on every surrogate key column (or composite unique via `dbt_utils.unique_combination_of_columns`)
- `relationships` tests on every FK column pointing to the referenced dimension

## Column Test Shorthand
Prefer the compact list form:
```yaml
tests: [not_null, unique]
```
Use the full form only when additional config is needed (e.g. `where`, `severity`).

## Accepted-Values Tests
Always list values in **UPPERCASE** to match the normalisation applied in staging:
```yaml
- accepted_values:
    values: ['BRONZE', 'SILVER', 'GOLD', 'PLATINUM', 'UNKNOWN']
```

## dbt_expectations Tests
Use for numeric range and regex checks — do not write singular tests for what `dbt_expectations` covers:
```yaml
- dbt_expectations.expect_column_values_to_be_between:
    min_value: 0
    where: "dq_flag = false"
- dbt_expectations.expect_column_values_to_match_regex:
    regex: '^[a-z0-9._%+\-]+@[a-z0-9.\-]+\.[a-z]{2,}$'
    where: "email_valid = true"
```

## sources.yml
- One `sources.yml` file at `models/staging/sources.yml` — not inside subdirectories
- Always set `loaded_at_field: _loaded_at`
- Always set `freshness.warn_after` and `freshness.error_after`
- Add column-level `not_null` tests on natural key columns

## seeds/schema.yml
- Every seed must have `not_null` + `unique` on the surrogate key column and the natural key column

## exposures.yml
- Lives at `dbt_project/exposures.yml`
- Required fields: `name`, `type`, `maturity`, `description`, `depends_on`, `owner`
- `depends_on` must use `ref()` syntax, not table names

## YAML Formatting
- 2-space indentation
- No trailing whitespace
- Boolean values unquoted: `true` / `false`
- String values that contain special characters (colons, brackets) must be quoted
