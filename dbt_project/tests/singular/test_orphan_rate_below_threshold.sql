-- =============================================================================
-- tests/singular/test_orphan_rate_below_threshold.sql
-- Purpose : Assert that the rate of unresolvable FK sentinel rows (-1) in
--           FCT_TRANSACTIONS does not exceed a defined threshold.
--
--           Acceptable thresholds:
--             customer_sk  orphan rate : < 0.1% of all transactions
--             date_sk      orphan rate : < 0.01% (should be near-zero)
--
--           Exceeding these thresholds indicates a systemic FK resolution
--           failure or a source data quality regression.
-- Failure  : Any row returned causes the test to FAIL.
-- =============================================================================

with counts as (

    select
        count(*)                                                      as total,
        sum(case when customer_sk      = {{ var('unknown_sk') }} then 1 else 0 end) as orphan_customer,
        sum(case when order_date_sk    = {{ var('unknown_sk') }} then 1 else 0 end) as orphan_date,
        sum(case when payment_method_sk = {{ var('unknown_sk') }} then 1 else 0 end) as orphan_pmt
    from {{ ref('fct_transactions') }}

),

thresholds as (

    select
        total,
        orphan_customer,
        orphan_date,
        orphan_pmt,
        round(100.0 * orphan_customer / nullif(total, 0), 4) as customer_orphan_pct,
        round(100.0 * orphan_date     / nullif(total, 0), 4) as date_orphan_pct,
        round(100.0 * orphan_pmt      / nullif(total, 0), 4) as pmt_orphan_pct
    from counts

)

select
    total,
    orphan_customer,
    customer_orphan_pct,
    orphan_date,
    date_orphan_pct,
    orphan_pmt,
    pmt_orphan_pct,
    'Orphan rate exceeds acceptable threshold' as failure_reason
from thresholds
where customer_orphan_pct > 0.1      -- BRD-09 threshold
   or date_orphan_pct     > 0.01
