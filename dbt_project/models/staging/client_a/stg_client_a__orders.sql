{{
  config(
    materialized = 'view',
    schema       = 'STAGING',
    tags         = ['staging', 'client_a', 'orders']
  )
}}

/*
  stg_client_a__orders
  --------------------
  Casts LANDING.CLIENT_A_ORDERS to typed columns.
  Deduplicates on (order_id) keeping latest load.
  Orphan FK check (customer_id existence) is deferred to the intermediate layer.
*/

with source as (

    select *
    from {{ source('client_a_csv', 'CLIENT_A_ORDERS') }}

),

deduped as (

    select *,
           row_number() over (
               partition by order_id
               order by _loaded_at desc
           ) as _row_num
    from source
    where order_id is not null

),

final as (

    select
        order_id,
        customer_id,
        'CLIENT_A'                                          as client_id,

        try_to_date(trim(order_date), 'YYYY-MM-DD')        as order_date,
        upper(trim(order_status))                           as order_status,

        try_to_number(trim(order_total), 18, 4)            as order_total,
        coalesce(nullif(trim(currency), ''), 'USD')        as currency,

        upper(trim(channel))                               as channel,
        upper(trim(payment_method))                        as payment_method,

        -- DQ: unparseable date or unrecognised status
        case
            when try_to_date(trim(order_date), 'YYYY-MM-DD') is null   then true
            when order_total is not null
              and try_to_number(trim(order_total), 18, 4) < 0
              and upper(trim(order_status)) != 'REFUNDED'               then true
            else false
        end                                                             as dq_flag,

        case
            when try_to_date(trim(order_date), 'YYYY-MM-DD') is null
                 then 'Unparseable order_date: ' || coalesce(order_date, 'NULL')
            when order_total is not null
              and try_to_number(trim(order_total), 18, 4) < 0
              and upper(trim(order_status)) != 'REFUNDED'
                 then 'Negative order_total on non-REFUNDED order (BRD-08)'
            else null
        end                                                             as dq_notes,

        _source_file,
        _loaded_at,
        current_timestamp()                                             as _transformed_at

    from deduped
    where _row_num = 1

)

select * from final
