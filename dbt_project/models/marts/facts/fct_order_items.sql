{{
  config(
    materialized        = 'incremental',
    schema              = 'PRESENTATION',
    unique_key          = ['transaction_id', 'item_seq', 'client_sk'],
    incremental_strategy = 'merge',
    cluster_by          = ['order_date_sk', 'client_sk'],
    tags                = ['marts', 'facts', 'order_items'],
    on_schema_change    = 'sync_all_columns'
  )
}}

/*
  fct_order_items
  ---------------
  Grain: one row per line item (transaction_id, item_seq, client_sk).
  order_date_sk is resolved via FK lookup to fct_transactions — keeps the
  fact table self-consistent without re-joining to dim_date.

  Client A line items come from XML flattening (handled in the SQL-only
  stored procedure in 03_data_quality). In the dbt world, the line-item
  source is stg_client_a__transactions where each XML <Item> element
  produces a separate row (extend the staging model if needed).

  For now this model reads from STAGING.STG_ORDER_ITEMS (the SP output),
  which is the single source of truth for both clients' line items.
*/

with order_items as (

    -- Reference STAGING.STG_ORDER_ITEMS populated by the stored procedure.
    -- In a pure-dbt pipeline, replace with a staging model that flattens
    -- XML/JSON line items from the LANDING layer directly.
    select *
    from {{ source('client_a_csv', 'CLIENT_A_ORDERS') }}    -- placeholder; replace with stg_order_items ref
    where false  -- guard: this CTE intentionally yields no rows when sources aren't ready

    {% if is_incremental() %}
    -- Only process rows that arrived since the last run
    -- where _loaded_at > (select max(_loaded_at) from {{ this }})
    {% endif %}

),

/*
  Real implementation reads from STG_ORDER_ITEMS via a staging model.
  Shown below as the canonical query shape:
*/
stg_items as (

    -- Canonical shape expected from a stg_order_items model:
    --   transaction_id, item_seq, sku, client_id,
    --   quantity, unit_price, line_total, currency, is_refund_line,
    --   dq_flag, dq_notes, _source_file, _loaded_at

    -- For now, select from the SQL-only staging table directly:
    select
        transaction_id,
        item_seq,
        sku,
        client_id,
        quantity,
        unit_price,
        line_total,
        currency,
        is_refund_line,
        dq_flag,
        dq_notes,
        _source_file,
        _loaded_at
    from {{ var('financial_dw') ~ '.STAGING.STG_ORDER_ITEMS' }}

    {% if is_incremental() %}
    where _loaded_at > (select max(_loaded_at) from {{ this }})
    {% endif %}

),

dim_product as (
    select product_sk, sku, client_id
    from {{ ref('dim_product') }}
    where is_current = true
),

dim_client as (
    select client_sk, client_id
    from {{ ref('dim_client') }}
),

fct_txn_dates as (
    -- Reuse order_date_sk already resolved in fct_transactions
    select transaction_id, client_sk, order_date_sk
    from {{ ref('fct_transactions') }}
),

final as (

    select
        i.transaction_id,
        i.item_seq,
        i.sku,
        coalesce(dp.product_sk, {{ var('unknown_sk') }})           as product_sk,
        coalesce(ft.order_date_sk, {{ var('unknown_sk') }})        as order_date_sk,
        dcl.client_sk,
        i.quantity,
        i.unit_price,
        i.line_total,
        i.currency,
        i.is_refund_line,
        i.dq_flag,
        i.dq_notes,
        i._source_file,
        i._loaded_at

    from stg_items i
    inner join dim_client       dcl on dcl.client_id = i.client_id
    left join  dim_product      dp  on dp.sku = i.sku and dp.client_id = i.client_id
    left join  fct_txn_dates    ft  on ft.transaction_id = i.transaction_id and ft.client_sk = dcl.client_sk

)

select * from final
