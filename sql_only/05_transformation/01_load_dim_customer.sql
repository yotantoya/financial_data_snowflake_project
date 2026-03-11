-- =============================================================================
-- 05_transformation / 01_load_dim_customer.sql
-- Purpose : SCD Type 2 MERGE for DIM_CUSTOMER.
--           Detects changes in: loyalty_tier, segment, email, is_active.
--           New customers → INSERT with is_current=TRUE.
--           Changed customers → expire old row, INSERT new version.
--           Unchanged customers → no action (MERGE skips).
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;
USE SCHEMA   PRESENTATION;
USE WAREHOUSE TRANSFORM_WH;

-- ---------------------------------------------------------------------------
-- STEP 1: Expire existing current rows where SCD-2 attributes have changed
-- ---------------------------------------------------------------------------
UPDATE PRESENTATION.DIM_CUSTOMER tgt
SET
    eff_end_date = CURRENT_DATE() - 1,
    is_current   = FALSE
FROM STAGING.STG_CUSTOMERS src
WHERE tgt.customer_id    = src.customer_id
  AND tgt.client_id      = src.client_id
  AND tgt.is_current     = TRUE
  AND (
       COALESCE(tgt.loyalty_tier, 'NULL') != COALESCE(src.loyalty_tier, 'NULL')
    OR COALESCE(tgt.segment,      'NULL') != COALESCE(src.segment,      'NULL')
    OR COALESCE(tgt.email,        'NULL') != COALESCE(src.email,        'NULL')
    OR tgt.is_active                      != src.is_active
  );

-- ---------------------------------------------------------------------------
-- STEP 2: Insert new versions (new customers + changed customers)
-- ---------------------------------------------------------------------------
INSERT INTO PRESENTATION.DIM_CUSTOMER (
    customer_id, client_id,
    first_name, last_name, full_name, email, email_valid,
    loyalty_tier, segment, signup_source, is_active,
    eff_start_date, eff_end_date, is_current,
    dq_flag, dq_notes,
    _source_table, _source_file, _batch_id
)
SELECT
    src.customer_id,
    src.client_id,
    src.first_name,
    src.last_name,
    src.full_name,
    src.email,
    src.email_valid,
    COALESCE(NULLIF(src.loyalty_tier,''), 'UNKNOWN'),
    COALESCE(NULLIF(src.segment,''),      'UNKNOWN'),
    src.signup_source,
    src.is_active,
    CURRENT_DATE()   AS eff_start_date,
    '9999-12-31'     AS eff_end_date,
    TRUE             AS is_current,
    src.dq_flag,
    src.dq_notes,
    src._source_table,
    src._source_file,
    src._batch_id
FROM STAGING.STG_CUSTOMERS src
WHERE NOT EXISTS (
    -- Skip if an identical current row already exists (no change → no new version)
    SELECT 1
    FROM PRESENTATION.DIM_CUSTOMER tgt
    WHERE tgt.customer_id   = src.customer_id
      AND tgt.client_id     = src.client_id
      AND tgt.is_current    = TRUE
      AND COALESCE(tgt.loyalty_tier,'NULL') = COALESCE(src.loyalty_tier,'NULL')
      AND COALESCE(tgt.segment,'NULL')      = COALESCE(src.segment,'NULL')
      AND COALESCE(tgt.email,'NULL')        = COALESCE(src.email,'NULL')
      AND tgt.is_active                     = src.is_active
);

-- ---------------------------------------------------------------------------
-- Note on performance:
--   For very large dimensions (millions of rows), replace the NOT EXISTS
--   anti-join with a HASH JOIN on (customer_id, client_id) + ROW_NUMBER
--   to avoid nested loop behaviour on non-clustered columns.
-- ---------------------------------------------------------------------------
