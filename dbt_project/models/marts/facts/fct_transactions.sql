{{
  config(
    materialized        = 'incremental',
    schema              = 'PRESENTATION',
    unique_key          = ['transaction_id', 'client_sk'],
    incremental_strategy = 'merge',
    cluster_by          = ['order_date_sk', 'client_sk'],
    tags                = ['marts', 'facts', 'transactions'],
    on_schema_change    = 'sync_all_columns'
  )
}}

/*
  fct_transactions
  ----------------
  Grain: one row per transaction (transaction_id, client_sk).
  Resolves all dimension surrogate keys; unresolvable FKs → sentinel -1 (BRD-09).

  Incremental strategy: MERGE on (transaction_id, client_sk).
  On a full refresh, all rows are replaced.
*/

with transactions as (

    select * from {{ ref('int_transactions_unified') }}

    {% if is_incremental() %}
    -- Only process rows that arrived since the last run
    where _loaded_at > (select max(_loaded_at) from {{ this }})
    {% endif %}

),

dim_date as (
    select date_sk, calendar_date from {{ ref('dim_date') }}
),

dim_customer as (
    select customer_sk, customer_id, client_id
    from {{ ref('dim_customer') }}
    where is_current = true
),

dim_payment_method as (
    select payment_method_sk, method_code
    from {{ ref('dim_payment_method') }}
),

dim_channel as (
    select channel_sk, channel_code
    from {{ ref('dim_channel') }}
),

dim_client as (
    select client_sk, client_id
    from {{ ref('dim_client') }}
),

-- Unknown sentinels for each dim
sentinels as (
    select
        (select payment_method_sk from dim_payment_method where method_code = 'UNKNOWN') as unknown_pmt_sk,
        (select channel_sk        from dim_channel         where channel_code = 'UNKNOWN') as unknown_ch_sk
),

final as (

    select
        t.transaction_id,
        t.order_id,
        t.order_status,

        -- Dimension key resolution (BRD-09: unresolvable → -1)
        coalesce(dd.date_sk,  {{ var('unknown_sk') }})                  as order_date_sk,
        coalesce(dc.customer_sk, {{ var('unknown_sk') }})               as customer_sk,
        coalesce(dpm.payment_method_sk, s.unknown_pmt_sk)               as payment_method_sk,
        coalesce(dch.channel_sk, s.unknown_ch_sk)                       as channel_sk,
        dcl.client_sk,

        t.payment_amount,
        t.payment_currency,
        t.is_refund,
        t.source_format,
        t.dq_flag,
        t.dq_notes,
        t._source_file,
        t._loaded_at

    from transactions t
    cross join sentinels s
    left join dim_date          dd  on dd.date_sk   = to_number(to_char(t.order_date, 'YYYYMMDD'))
    left join dim_customer      dc  on dc.customer_id = t.customer_id and dc.client_id = t.client_id
    left join dim_payment_method dpm on dpm.method_code = upper(regexp_replace(t.payment_method, '\\s', ''))
    left join dim_channel       dch on dch.channel_code = upper(coalesce(nullif(trim(t.channel), ''), 'UNKNOWN'))
    inner join dim_client       dcl on dcl.client_id = t.client_id

)

select * from final
