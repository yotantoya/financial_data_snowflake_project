{{
  config(
    materialized = 'view',
    schema       = 'STAGING',
    tags         = ['staging', 'client_b', 'transactions', 'json']
  )
}}

/*
  stg_client_b__transactions
  --------------------------
  Flattens LANDING.CLIENT_C_TRANSACTIONS_JSON using LATERAL FLATTEN on
  the `transactions` array inside each JSON document row.

  Applies:
    BRD-07 : Negative amount + REFUNDED → is_refund = TRUE
    BRD-08 : Negative amount + non-REFUNDED → dq_flag
    BRD-14 : Deduplicate JSON transactions by txn_id
    BRD-15 : Missing payment_method → 'UNKNOWN'
*/

with raw as (

    select raw_json, _source_file, _loaded_at
    from {{ source('client_b_json', 'CLIENT_C_TRANSACTIONS_JSON') }}

),

flattened as (

    select
        txn.value:txn_id::varchar                                   as transaction_id_raw,
        txn.value:order_id::varchar                                 as order_id,
        txn.value:customer_id::varchar                              as customer_id,
        txn.value:order_date::varchar                               as order_date_raw,
        txn.value:order_status::varchar                             as order_status_raw,
        coalesce(
            nullif(upper(trim(txn.value:payment_method::varchar)), ''),
            'UNKNOWN'
        )                                                           as payment_method,
        txn.value:amount::varchar                                   as amount_raw,
        coalesce(nullif(txn.value:currency::varchar, ''), 'USD')   as payment_currency,
        upper(trim(txn.value:channel::varchar))                    as channel,
        txn.value                                                   as raw_element,
        raw._source_file,
        raw._loaded_at
    from raw,
    lateral flatten(input => raw_json:transactions) txn

),

typed as (

    select
        nullif(trim(transaction_id_raw), '')                        as transaction_id,
        trim(order_id)                                              as order_id,
        trim(customer_id)                                           as customer_id,
        'CLIENT_B'                                                  as client_id,

        try_to_date(trim(order_date_raw), 'YYYY-MM-DD')            as order_date,
        upper(trim(order_status_raw))                              as order_status,
        payment_method,
        try_to_number(trim(amount_raw), 18, 4)                     as payment_amount,
        payment_currency,
        channel,
        'JSON'                                                      as source_format,

        case
            when try_to_number(trim(amount_raw), 18, 4) < 0
              and upper(trim(order_status_raw)) = 'REFUNDED' then true
            else false
        end                                                         as is_refund,

        case
            when nullif(trim(transaction_id_raw), '') is null       then true
            when try_to_number(trim(amount_raw), 18, 4) < 0
              and upper(trim(order_status_raw)) != 'REFUNDED'       then true
            when try_to_date(trim(order_date_raw), 'YYYY-MM-DD') is null then true
            else false
        end                                                         as dq_flag,

        case
            when nullif(trim(transaction_id_raw), '') is null
                 then 'Empty txn_id (BRD-11)'
            when try_to_number(trim(amount_raw), 18, 4) < 0
              and upper(trim(order_status_raw)) != 'REFUNDED'
                 then 'Negative amount on non-REFUNDED transaction (BRD-08)'
            when try_to_date(trim(order_date_raw), 'YYYY-MM-DD') is null
                 then 'Unparseable order_date: ' || coalesce(order_date_raw,'NULL')
            else null
        end                                                         as dq_notes,

        _source_file,
        _loaded_at,
        current_timestamp()                                         as _transformed_at

    from flattened

),

deduped as (   -- BRD-14

    select *,
           row_number() over (
               partition by transaction_id, client_id
               order by _loaded_at desc
           ) as _row_num
    from typed
    where transaction_id is not null

)

select * exclude (_row_num)
from deduped
where _row_num = 1
