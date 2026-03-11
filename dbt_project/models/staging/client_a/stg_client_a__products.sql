{{
  config(
    materialized = 'view',
    schema       = 'STAGING',
    tags         = ['staging', 'client_a', 'products']
  )
}}

/*
  stg_client_a__products
  ----------------------
  Casts LANDING.CLIENT_A_PRODUCTS to typed columns.
  Applies:
    BRD-05 : normalise sku to UPPER(TRIM(...))
    BRD-06 : flag negative unit_price rows (quarantine handled by stored procedure;
             dbt staging view only flags — does not drop rows)
*/

with source as (

    select *
    from {{ source('client_a_csv', 'CLIENT_A_PRODUCTS') }}

),

deduped as (

    select *,
           row_number() over (
               partition by upper(trim(sku))
               order by _loaded_at desc
           ) as _row_num
    from source
    where sku is not null

),

final as (

    select
        upper(trim(sku))                                        as sku,
        'CLIENT_A'                                              as client_id,
        coalesce(nullif(trim(product_name), ''), 'Unknown Product') as product_name,
        coalesce(nullif(upper(trim(category)), ''), 'UNKNOWN') as category,

        try_to_number(trim(unit_price), 18, 4)                 as unit_price,
        coalesce(nullif(trim(currency), ''), 'USD')            as currency,

        case
            when upper(trim(is_active)) in ('TRUE','1','YES','ACTIVE') then true
            else false
        end                                                     as is_active,

        -- BRD-06
        case
            when try_to_number(trim(unit_price), 18, 4) < 0   then true
            when try_to_number(trim(unit_price), 18, 4) = 0   then true  -- zero-price flag
            else false
        end                                                     as dq_flag,

        case
            when try_to_number(trim(unit_price), 18, 4) < 0
                 then 'Negative unit_price (BRD-06)'
            when try_to_number(trim(unit_price), 18, 4) = 0
                 then 'Zero unit_price — may be placeholder (BRD-06)'
            else null
        end                                                     as dq_notes,

        _source_file,
        _loaded_at,
        current_timestamp()                                     as _transformed_at

    from deduped
    where _row_num = 1

)

select * from final
