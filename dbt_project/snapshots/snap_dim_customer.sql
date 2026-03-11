{% snapshot snap_dim_customer %}

{{
    config(
        target_schema  = 'PRESENTATION',
        unique_key     = 'surrogate_key',
        strategy       = 'check',
        check_cols     = ['loyalty_tier', 'segment', 'email', 'is_active'],
        invalidate_hard_deletes = true
    )
}}

/*
  snap_dim_customer
  -----------------
  dbt snapshot implementing SCD Type 2 on the unified customer spine.
  dbt automatically manages:
    - dbt_scd_id       (unique snapshot row identifier)
    - dbt_updated_at   (when this version was inserted/updated)
    - dbt_valid_from   (open date of this version)
    - dbt_valid_to     (NULL for current; set when a new version is created)

  The check_cols list drives which attribute changes create a new version.
  When invalidate_hard_deletes = true, rows that disappear from the source
  are automatically closed off (dbt_valid_to set to current timestamp).
*/

select
    surrogate_key,
    customer_id,
    client_id,
    first_name,
    last_name,
    full_name,
    email,
    email_valid,
    loyalty_tier,
    segment,
    signup_source,
    is_active,
    dq_flag,
    dq_notes,
    _source_file,
    _loaded_at
from {{ ref('int_customers_unified') }}

{% endsnapshot %}
