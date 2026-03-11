---
description: Scaffold a complete dbt model set (staging + intermediate extension + mart) for a new entity
---

# Scaffold a New dbt Model Set

Use this prompt to generate a full model vertical slice for a new entity (new table type) entering the warehouse.

## Required Inputs

Before running this prompt, confirm:
- **Entity name**: snake_case singular noun (e.g. `returns`, `shipments`)
- **Source clients**: CLIENT_A / CLIENT_B / both
- **Layer destination**: does this feed a new fact, extend an existing fact, or become a new dimension?
- **Grain**: one row per what?
- **Natural key column(s)**: used for deduplication (BRD-01)
- **SCD strategy** (if dimension): Type 1 or Type 2?

## Tasks to Complete

### 1. sources.yml

In `models/staging/sources.yml`, add a new `tables:` entry under the appropriate source for each client.

### 2. Staging models

Create `models/staging/<client>/stg_<client>__<entity>.sql` for each client:

```sql
-- Materialization: view (staging layer)
{{ config(materialized='view') }}

WITH source AS (
    SELECT * FROM {{ source('<client>', '<LANDING_TABLE>') }}
),
renamed AS (
    SELECT
        -- natural key
        <natural_key_col>                          AS <entity>_id,
        -- ... other columns with type-safe casts ...
        CURRENT_TIMESTAMP                          AS _loaded_at
    FROM source
),
deduped AS (
    -- BRD-01: deduplicate by natural key, keep latest
    SELECT * FROM renamed
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY <entity>_id ORDER BY _loaded_at DESC
    ) = 1
)
SELECT * FROM deduped
```

### 3. Intermediate model (if unioning clients)

Extend or create `models/intermediate/int_<entity>_unified.sql`:

```sql
{{ config(materialized='ephemeral') }}

WITH client_a AS (
    SELECT *, 'CLIENT_A' AS client_id FROM {{ ref('stg_client_a__<entity>') }}
),
client_b AS (
    SELECT *, 'CLIENT_B' AS client_id FROM {{ ref('stg_client_b__<entity>') }}
)
SELECT * FROM client_a
UNION ALL
SELECT * FROM client_b
```

### 4. Mart model

**If new dimension:**
- Create `models/marts/dimensions/dim_<entity>.sql`
- Materialization: `table` (Type 1) or `snapshot` config (Type 2)
- Add surrogate key: `{{ dbt_utils.generate_surrogate_key(['<natural_key>']) }} AS <entity>_sk`
- Add unknown sentinel row via a UNION with `<entity>_sk = {{ var('unknown_sk') }}`
- Add post-hook: `{{ grant_select_to_analyst(this) }}`

**If new fact:**
- Create `models/marts/facts/fct_<entity>.sql`
- Materialization: `incremental` with `unique_key`
- Add FK joins to all relevant dimensions, defaulting to `{{ var('unknown_sk') }}` on no match (BRD-09)
- Add post-hooks: `{{ grant_select_to_analyst(this) }}` and `{{ apply_cluster_keys(this) }}`

### 5. schema.yml

Add model documentation and tests to the relevant `schema.yml`:
- Surrogate key: `not_null` + `unique`
- Natural key in staging: `not_null` + `unique`
- Foreign keys in facts: `not_null`
- Enum columns: `accepted_values` (all values UPPERCASE)

## Naming Conventions

| Layer | Pattern |
|-------|---------|
| Staging | `stg_<client>__<entity>` |
| Intermediate | `int_<entity>_unified` |
| Dimension | `dim_<entity>` |
| Fact | `fct_<entity>` |
| Snapshot | `snap_dim_<entity>` |

Double underscore separates source from entity in staging only.
