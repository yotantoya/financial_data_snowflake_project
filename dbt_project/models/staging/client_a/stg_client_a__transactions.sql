{{
  config(
    materialized = 'view',
    schema       = 'STAGING',
    tags         = ['staging', 'client_a', 'transactions', 'xml']
  )
}}

/*
  stg_client_a__transactions
  --------------------------
  Parses XML VARIANT rows from LANDING.CLIENT_A_TRANSACTIONS_XML using
  XMLGET() and extracts one row per <Transaction> element via LATERAL FLATTEN.

  Applies:
    BRD-07 : Negative amount + REFUNDED status → is_refund = TRUE (accept)
    BRD-08 : Negative amount + non-REFUNDED → dq_flag = TRUE (quarantined by SP; dbt flags)
    BRD-10 : <LastLastName> schema drift → map to last_name
    BRD-11 : Empty <TxnID> → dq_flag = TRUE
    BRD-15 : Missing payment_method → 'UNKNOWN'
*/

with raw as (

    select raw_xml, _source_file, _loaded_at
    from {{ source('client_a_xml', 'CLIENT_A_TRANSACTIONS_XML') }}

),

flattened as (

    -- Flatten <Transactions><Transaction>...</Transaction></Transactions>
    select
        xmlget(t.value, 'TxnID'):'$'::varchar              as transaction_id_raw,
        xmlget(t.value, 'OrderID'):'$'::varchar            as order_id,
        xmlget(t.value, 'CustomerID'):'$'::varchar         as customer_id,
        xmlget(t.value, 'OrderDate'):'$'::varchar          as order_date_raw,
        xmlget(t.value, 'OrderStatus'):'$'::varchar        as order_status_raw,
        xmlget(t.value, 'PaymentMethod'):'$'::varchar      as payment_method_raw,
        xmlget(t.value, 'Amount'):'$'::varchar             as amount_raw,
        xmlget(t.value, 'Currency'):'$'::varchar           as currency_raw,
        xmlget(t.value, 'Channel'):'$'::varchar            as channel_raw,
        -- BRD-10: try LastName first; fall back to LastLastName (schema drift)
        coalesce(
            nullif(xmlget(t.value, 'LastName'):'$'::varchar, ''),
            nullif(xmlget(t.value, 'LastLastName'):'$'::varchar, '')
        )                                                   as last_name_raw,
        t.value                                             as raw_element,
        raw._source_file,
        raw._loaded_at
    from raw,
    lateral flatten(input => raw_xml, path => 'Transactions.Transaction') t

),

typed as (

    select
        nullif(trim(transaction_id_raw), '')                as transaction_id,
        trim(order_id)                                      as order_id,
        trim(customer_id)                                   as customer_id,
        'CLIENT_A'                                          as client_id,

        try_to_date(trim(order_date_raw), 'YYYY-MM-DD')    as order_date,
        upper(trim(order_status_raw))                       as order_status,
        coalesce(nullif(upper(trim(payment_method_raw)),''), 'UNKNOWN') as payment_method,
        try_to_number(trim(amount_raw), 18, 4)             as payment_amount,
        coalesce(nullif(trim(currency_raw), ''), 'USD')    as payment_currency,
        upper(trim(channel_raw))                           as channel,
        trim(last_name_raw)                                as last_name,
        'XML'                                               as source_format,

        -- BRD-07 / BRD-08: refund logic
        case
            when try_to_number(trim(amount_raw), 18, 4) < 0
              and upper(trim(order_status_raw)) = 'REFUNDED' then true
            else false
        end                                                 as is_refund,

        -- DQ flags
        case
            when nullif(trim(transaction_id_raw), '') is null         then true  -- BRD-11
            when try_to_number(trim(amount_raw), 18, 4) < 0
              and upper(trim(order_status_raw)) != 'REFUNDED'         then true  -- BRD-08
            when try_to_date(trim(order_date_raw), 'YYYY-MM-DD') is null then true
            else false
        end                                                             as dq_flag,

        case
            when nullif(trim(transaction_id_raw), '') is null
                 then 'Empty TxnID (BRD-11)'
            when try_to_number(trim(amount_raw), 18, 4) < 0
              and upper(trim(order_status_raw)) != 'REFUNDED'
                 then 'Negative amount on non-REFUNDED transaction (BRD-08)'
            when try_to_date(trim(order_date_raw), 'YYYY-MM-DD') is null
                 then 'Unparseable order_date: ' || coalesce(order_date_raw, 'NULL')
            else null
        end                                                             as dq_notes,

        _source_file,
        _loaded_at,
        current_timestamp()                                             as _transformed_at

    from flattened

),

deduped as (

    select *,
           row_number() over (
               partition by transaction_id, client_id
               order by _loaded_at desc
           ) as _row_num
    from typed
    where transaction_id is not null     -- BRD-11: exclude empty TxnID after dedup

)

select * exclude (_row_num)
from deduped
where _row_num = 1
