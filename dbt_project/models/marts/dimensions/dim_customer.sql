{{
  config(
    materialized  = 'table',
    schema        = 'PRESENTATION',
    tags          = ['marts', 'dimensions', 'customer'],
    cluster_by    = ['client_id', 'dbt_valid_to']
  )
}}

/*
  dim_customer
  ------------
  Reads from the dbt snapshot snap_dim_customer which manages SCD2 audit columns
  (dbt_valid_from, dbt_valid_to, dbt_scd_id).

  Translates snapshot columns to the Kimball-standard naming convention:
    dbt_valid_from  → eff_start_date
    dbt_valid_to    → eff_end_date  (NULL = current row → coalesced to '9999-12-31')
    dbt_valid_to IS NULL → is_current

  Also adds the Unknown sentinel row (customer_sk = -1).
*/

with snapshot as (

    select * from {{ ref('snap_dim_customer') }}

),

-- Add unknown sentinel (must have a stable sk value — use -1 convention)
unknown as (

    select
        -1                          as customer_sk,    -- sentinel
        'UNKNOWN'                   as customer_id,
        'UNKNOWN'                   as client_id,
        'Unknown'                   as first_name,
        'Customer'                  as last_name,
        'Unknown Customer'          as full_name,
        null                        as email,
        false                       as email_valid,
        'UNKNOWN'                   as loyalty_tier,
        'UNKNOWN'                   as segment,
        null                        as signup_source,
        false                       as is_active,
        cast('1900-01-01' as date)  as eff_start_date,
        cast('9999-12-31' as date)  as eff_end_date,
        true                        as is_current,
        false                       as dq_flag,
        null                        as dq_notes

),

final as (

    select
        {{ dbt_utils.generate_surrogate_key(['dbt_scd_id']) }} as customer_sk,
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
        cast(dbt_valid_from as date)                        as eff_start_date,
        coalesce(cast(dbt_valid_to as date),
                 cast('9999-12-31' as date))                as eff_end_date,
        (dbt_valid_to is null)                              as is_current,
        dq_flag,
        dq_notes
    from snapshot

)

select -1 as customer_sk, * exclude (customer_sk) from unknown
union all
select * from final
