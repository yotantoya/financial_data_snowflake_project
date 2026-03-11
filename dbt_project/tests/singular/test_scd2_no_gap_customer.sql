-- =============================================================================
-- tests/singular/test_scd2_no_gap_customer.sql
-- Purpose : For every customer natural key that has more than one SCD2 version
--           in DIM_CUSTOMER, assert that there are no date gaps between
--           consecutive versions.
--
--           A gap means eff_start_date[n] != eff_end_date[n-1] + 1 day.
--           This would cause a transaction to fall into a "black hole"
--           where no valid SCD2 version can be resolved.
-- Failure  : Any row returned causes the test to FAIL.
-- =============================================================================

with versioned as (

    select
        customer_id,
        client_id,
        eff_start_date,
        eff_end_date,
        lead(eff_start_date) over (
            partition by customer_id, client_id
            order by eff_start_date
        ) as next_version_start
    from {{ ref('dim_customer') }}
    where customer_sk != {{ var('unknown_sk') }}

)

select
    customer_id,
    client_id,
    eff_end_date,
    next_version_start,
    'SCD2 date gap detected' as failure_reason
from versioned
where next_version_start is not null
  and dateadd('day', 1, eff_end_date) != next_version_start
