{{
  config(
    materialized  = 'table',
    schema        = 'PRESENTATION',
    tags          = ['marts', 'dimensions', 'product'],
    cluster_by    = ['client_id', 'dbt_valid_to']
  )
}}

/*
  dim_product
  -----------
  Reads from snap_dim_product; same SCD2 → Kimball translation as dim_customer.
  Unknown sentinel row: product_sk = -1.
*/

with snapshot as (

    select * from {{ ref('snap_dim_product') }}

),

unknown as (

    select
        -1                          as product_sk,
        'UNKNOWN'                   as sku,
        'UNKNOWN'                   as client_id,
        'Unknown Product'           as product_name,
        'UNKNOWN'                   as category,
        cast(0 as number(18,4))     as unit_price,
        'USD'                       as currency,
        false                       as is_active,
        cast('1900-01-01' as date)  as eff_start_date,
        cast('9999-12-31' as date)  as eff_end_date,
        true                        as is_current,
        false                       as dq_flag,
        null                        as dq_notes

),

final as (

    select
        {{ dbt_utils.generate_surrogate_key(['dbt_scd_id']) }} as product_sk,
        sku,
        client_id,
        product_name,
        category,
        unit_price,
        currency,
        is_active,
        cast(dbt_valid_from as date)                        as eff_start_date,
        coalesce(cast(dbt_valid_to as date),
                 cast('9999-12-31' as date))                as eff_end_date,
        (dbt_valid_to is null)                              as is_current,
        dq_flag,
        dq_notes
    from snapshot

)

select -1 as product_sk, * exclude (product_sk) from unknown
union all
select * from final
