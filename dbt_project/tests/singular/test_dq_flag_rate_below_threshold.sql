-- =============================================================================
-- tests/singular/test_dq_flag_rate_below_threshold.sql
-- Purpose : Alert when the overall DQ flag rate in any staging model
--           exceeds 5%. Rates above this threshold suggest a major upstream
--           schema change or source data regression requiring investigation.
-- Failure  : Any row returned causes the test to FAIL.
-- =============================================================================

with dq_rates as (

    select 'stg_client_a__customers' as model_name,
           count(*) as total,
           sum(case when dq_flag then 1 else 0 end) as flagged
    from {{ ref('stg_client_a__customers') }}

    union all

    select 'stg_client_b__customers',
           count(*), sum(case when dq_flag then 1 else 0 end)
    from {{ ref('stg_client_b__customers') }}

    union all

    select 'stg_client_a__transactions',
           count(*), sum(case when dq_flag then 1 else 0 end)
    from {{ ref('stg_client_a__transactions') }}

    union all

    select 'stg_client_b__transactions',
           count(*), sum(case when dq_flag then 1 else 0 end)
    from {{ ref('stg_client_b__transactions') }}

    union all

    select 'stg_client_b__payments',
           count(*), sum(case when dq_flag then 1 else 0 end)
    from {{ ref('stg_client_b__payments') }}

)

select
    model_name,
    total,
    flagged,
    round(100.0 * flagged / nullif(total, 0), 2) as dq_rate_pct,
    'DQ flag rate exceeds 5% threshold — investigate source data' as failure_reason
from dq_rates
where round(100.0 * flagged / nullif(total, 0), 2) > 5.0
