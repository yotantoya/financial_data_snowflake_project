-- =============================================================================
-- tests/singular/test_fct_no_future_dates.sql
-- Purpose : Assert that no transaction in FCT_TRANSACTIONS has an order_date
--           in the future. A future-dated transaction indicates a source data
--           error or timezone handling problem.
-- Failure  : Any row returned by this query causes the test to FAIL.
-- =============================================================================

select
    transaction_id,
    client_sk,
    order_date_sk,
    'Future-dated transaction' as failure_reason
from {{ ref('fct_transactions') }}
where order_date_sk != {{ var('unknown_sk') }}
  and to_date(to_varchar(order_date_sk), 'YYYYMMDD') > current_date()
