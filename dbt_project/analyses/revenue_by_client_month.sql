-- =============================================================================
-- analyses/revenue_by_client_month.sql
-- Purpose : Ad-hoc revenue analysis — total and refund-adjusted revenue
--           by client and calendar month. Not materialised; run with dbt compile
--           then execute in Snowflake or BI tool.
--
--           Run: dbt compile --select analyses/revenue_by_client_month.sql
-- =============================================================================

with transactions as (

    select
        ft.transaction_id,
        ft.client_sk,
        ft.order_date_sk,
        ft.payment_amount,
        ft.is_refund,
        ft.order_status
    from {{ ref('fct_transactions') }} ft
    where ft.dq_flag = false

),

date_info as (

    select date_sk, calendar_date, year_number, month_number, month_name
    from {{ ref('dim_date') }}

),

client_info as (

    select client_sk, client_id, client_name
    from {{ ref('dim_client') }}

)

select
    ci.client_id,
    ci.client_name,
    di.year_number,
    di.month_number,
    di.month_name,
    count(t.transaction_id)                                         as transaction_count,
    sum(case when not t.is_refund then t.payment_amount else 0 end) as gross_revenue,
    sum(case when t.is_refund     then t.payment_amount else 0 end) as refund_amount,
    sum(t.payment_amount)                                           as net_revenue,
    round(100.0 * sum(case when t.is_refund then 1 else 0 end)
          / nullif(count(*), 0), 2)                                 as refund_rate_pct
from transactions t
inner join date_info   di on di.date_sk   = t.order_date_sk
inner join client_info ci on ci.client_sk = t.client_sk
group by 1, 2, 3, 4, 5
order by ci.client_id, di.year_number, di.month_number
