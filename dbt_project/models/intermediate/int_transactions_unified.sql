{{
  config(
    materialized = 'ephemeral',
    tags         = ['intermediate', 'transactions']
  )
}}

/*
  int_transactions_unified
  ------------------------
  UNIONs Client A XML transactions and Client B JSON transactions into a
  single transaction spine with identical column names and types.

  Note: line-item detail (order items) is handled in int_order_items_unified.
        This model contains only transaction-header level fields.
*/

with client_a as (

    select
        {{ dbt_utils.generate_surrogate_key(['client_id', 'transaction_id']) }} as surrogate_key,
        transaction_id,
        order_id,
        customer_id,
        client_id,
        order_date,
        order_status,
        payment_method,
        payment_amount,
        payment_currency,
        channel,
        is_refund,
        source_format,
        dq_flag,
        dq_notes,
        _source_file,
        _loaded_at,
        _transformed_at
    from {{ ref('stg_client_a__transactions') }}

),

client_b as (

    select
        {{ dbt_utils.generate_surrogate_key(['client_id', 'transaction_id']) }} as surrogate_key,
        transaction_id,
        order_id,
        customer_id,
        client_id,
        order_date,
        order_status,
        payment_method,
        payment_amount,
        payment_currency,
        channel,
        is_refund,
        source_format,
        dq_flag,
        dq_notes,
        _source_file,
        _loaded_at,
        _transformed_at
    from {{ ref('stg_client_b__transactions') }}

),

unioned as (

    select * from client_a
    union all
    select * from client_b

)

select * from unioned
