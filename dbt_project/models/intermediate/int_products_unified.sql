{{
  config(
    materialized = 'ephemeral',
    tags         = ['intermediate', 'products']
  )
}}

/*
  int_products_unified
  --------------------
  UNIONs Client A and Client B staged products.
  Adds deterministic surrogate_key on (client_id, sku).
*/

with client_a as (

    select * from {{ ref('stg_client_a__products') }}

),

client_b as (

    select * from {{ ref('stg_client_b__products') }}

),

unioned as (

    select
        {{ dbt_utils.generate_surrogate_key(['client_id', 'sku']) }} as surrogate_key,
        sku,
        client_id,
        product_name,
        category,
        unit_price,
        currency,
        is_active,
        dq_flag,
        dq_notes,
        _source_file,
        _loaded_at,
        _transformed_at
    from client_a

    union all

    select
        {{ dbt_utils.generate_surrogate_key(['client_id', 'sku']) }} as surrogate_key,
        sku,
        client_id,
        product_name,
        category,
        unit_price,
        currency,
        is_active,
        dq_flag,
        dq_notes,
        _source_file,
        _loaded_at,
        _transformed_at
    from client_b

)

select * from unioned
