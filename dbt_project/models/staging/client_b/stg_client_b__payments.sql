{{
  config(
    materialized = 'view',
    schema       = 'STAGING',
    tags         = ['staging', 'client_b', 'payments']
  )
}}

/*
  stg_client_b__payments
  ----------------------
  Client B has a separate Payments file (no equivalent in Client A).
  Applies:
    BRD-12 : Zero-amount payments → flag, do not quarantine
    BRD-08 : Negative amount + non-REFUNDED → dq_flag
*/

with source as (

    select *
    from {{ source('client_b_csv', 'CLIENT_C_PAYMENTS') }}

),

deduped as (

    select *,
           row_number() over (
               partition by payment_id
               order by _loaded_at desc
           ) as _row_num
    from source
    where payment_id is not null

),

final as (

    select
        payment_id,
        order_id,
        customer_id,
        'CLIENT_B'                                           as client_id,

        try_to_date(trim(payment_date), 'YYYY-MM-DD')       as payment_date,
        try_to_number(trim(amount), 18, 4)                  as amount,
        coalesce(nullif(trim(currency), ''), 'USD')         as currency,
        coalesce(nullif(upper(trim(payment_method)), ''), 'UNKNOWN') as payment_method,
        upper(trim(payment_status))                         as payment_status,

        case
            when try_to_number(trim(amount), 18, 4) < 0
              and upper(trim(payment_status)) = 'REFUNDED'  then true
            else false
        end                                                  as is_refund,

        case
            when try_to_number(trim(amount), 18, 4) = 0    then true  -- BRD-12
            when try_to_number(trim(amount), 18, 4) < 0
              and upper(trim(payment_status)) != 'REFUNDED' then true  -- BRD-08
            when try_to_date(trim(payment_date), 'YYYY-MM-DD') is null then true
            else false
        end                                                              as dq_flag,

        case
            when try_to_number(trim(amount), 18, 4) = 0
                 then 'Zero payment amount (BRD-12)'
            when try_to_number(trim(amount), 18, 4) < 0
              and upper(trim(payment_status)) != 'REFUNDED'
                 then 'Negative amount on non-REFUNDED payment (BRD-08)'
            when try_to_date(trim(payment_date), 'YYYY-MM-DD') is null
                 then 'Unparseable payment_date: ' || coalesce(payment_date,'NULL')
            else null
        end                                                              as dq_notes,

        _source_file,
        _loaded_at,
        current_timestamp()                                              as _transformed_at

    from deduped
    where _row_num = 1

)

select * from final
