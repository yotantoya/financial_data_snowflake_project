-- =============================================================================
-- tests/singular/test_payment_sign_consistency.sql
-- Purpose : Assert that all non-refund, non-DQ-flagged transactions have a
--           positive payment_amount, and all refund-flagged transactions
--           have a non-positive amount (BRD-07/08).
-- Failure  : Any row returned causes the test to FAIL.
-- =============================================================================

-- Case 1: Non-refund with negative amount (should have been quarantined)
select
    transaction_id,
    client_sk,
    payment_amount,
    is_refund,
    order_status,
    'Non-refund transaction with negative amount (BRD-08 violation)' as failure_reason
from {{ ref('fct_transactions') }}
where is_refund = false
  and dq_flag   = false
  and payment_amount < 0

union all

-- Case 2: Refund with positive amount > 0 (suspicious — refunds should be ≤ 0)
select
    transaction_id,
    client_sk,
    payment_amount,
    is_refund,
    order_status,
    'Refund-flagged transaction with positive payment_amount (BRD-07 check)' as failure_reason
from {{ ref('fct_transactions') }}
where is_refund = true
  and payment_amount > 0
  and dq_flag   = false
