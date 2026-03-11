{% snapshot snap_dim_product %}

{{
    config(
        target_schema  = 'PRESENTATION',
        unique_key     = 'surrogate_key',
        strategy       = 'check',
        check_cols     = ['unit_price', 'category', 'product_name', 'is_active'],
        invalidate_hard_deletes = true
    )
}}

/*
  snap_dim_product
  ----------------
  SCD Type 2 on the unified product catalogue.
  Tracks unit_price, category, and product_name changes over time
  so FCT_ORDER_ITEMS can be joined to the historically accurate price
  at the time of sale.
*/

select
    surrogate_key,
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
    _loaded_at
from {{ ref('int_products_unified') }}

{% endsnapshot %}
