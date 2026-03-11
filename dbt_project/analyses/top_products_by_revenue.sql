-- =============================================================================
-- analyses/top_products_by_revenue.sql
-- Purpose : Top 20 products by net revenue in the current calendar year.
-- Run    : dbt compile --select analyses/top_products_by_revenue.sql
-- =============================================================================

with order_items as (

    select
        oi.product_sk,
        oi.client_sk,
        oi.quantity,
        oi.line_total,
        oi.is_refund_line
    from {{ ref('fct_order_items') }} oi
    inner join {{ ref('dim_date') }} dd on dd.date_sk = oi.order_date_sk
    where dd.year_number = year(current_date())
      and oi.dq_flag = false

),

product_info as (

    select product_sk, sku, product_name, category, unit_price
    from {{ ref('dim_product') }}
    where is_current = true

),

client_info as (

    select client_sk, client_id
    from {{ ref('dim_client') }}

)

select
    ci.client_id,
    p.sku,
    p.product_name,
    p.category,
    sum(oi.quantity)                                                as total_units_sold,
    sum(case when not oi.is_refund_line then oi.line_total else 0 end) as gross_revenue,
    sum(case when oi.is_refund_line     then oi.line_total else 0 end) as refund_revenue,
    sum(oi.line_total)                                             as net_revenue
from order_items oi
inner join product_info p  on p.product_sk  = oi.product_sk
inner join client_info  ci on ci.client_sk  = oi.client_sk
group by 1, 2, 3, 4
order by net_revenue desc
limit 20
