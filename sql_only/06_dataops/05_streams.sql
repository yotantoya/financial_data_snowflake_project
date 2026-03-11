-- =============================================================================
-- 06_dataops / 05_streams.sql
-- Purpose : Snowflake Streams for change-data-capture on LANDING tables.
--           Streams allow tasks to detect new rows and trigger only when
--           there is genuinely new data to process (SYSTEM$STREAM_HAS_DATA).
--
-- Pattern : Append-only streams on LANDING tables are the most efficient
--           option because rows are only ever inserted (never updated/deleted
--           in a raw landing zone).
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;
USE ROLE SYSADMIN;

-- ---------------------------------------------------------------------------
-- Client A — CSV streams
-- ---------------------------------------------------------------------------
CREATE STREAM IF NOT EXISTS LANDING.STRM_CLIENT_A_CUSTOMERS
    ON TABLE LANDING.CLIENT_A_CUSTOMERS
    APPEND_ONLY = TRUE
    COMMENT = 'CDC stream: new rows on CLIENT_A_CUSTOMERS landing table';

CREATE STREAM IF NOT EXISTS LANDING.STRM_CLIENT_A_ORDERS
    ON TABLE LANDING.CLIENT_A_ORDERS
    APPEND_ONLY = TRUE
    COMMENT = 'CDC stream: new rows on CLIENT_A_ORDERS landing table';

CREATE STREAM IF NOT EXISTS LANDING.STRM_CLIENT_A_PRODUCTS
    ON TABLE LANDING.CLIENT_A_PRODUCTS
    APPEND_ONLY = TRUE
    COMMENT = 'CDC stream: new rows on CLIENT_A_PRODUCTS landing table';

-- ---------------------------------------------------------------------------
-- Client A — XML (VARIANT) streams
-- ---------------------------------------------------------------------------
CREATE STREAM IF NOT EXISTS LANDING.STRM_CLIENT_A_TRANSACTIONS_XML
    ON TABLE LANDING.CLIENT_A_TRANSACTIONS_XML
    APPEND_ONLY = TRUE
    COMMENT = 'CDC stream: new XML transaction records loaded via Snowpipe';

-- ---------------------------------------------------------------------------
-- Client B / Client C — CSV streams
-- ---------------------------------------------------------------------------
CREATE STREAM IF NOT EXISTS LANDING.STRM_CLIENT_C_CUSTOMERS
    ON TABLE LANDING.CLIENT_C_CUSTOMERS
    APPEND_ONLY = TRUE
    COMMENT = 'CDC stream: new rows on CLIENT_C_CUSTOMERS landing table';

CREATE STREAM IF NOT EXISTS LANDING.STRM_CLIENT_C_ORDERS
    ON TABLE LANDING.CLIENT_C_ORDERS
    APPEND_ONLY = TRUE
    COMMENT = 'CDC stream: new rows on CLIENT_C_ORDERS landing table';

CREATE STREAM IF NOT EXISTS LANDING.STRM_CLIENT_C_PRODUCTS
    ON TABLE LANDING.CLIENT_C_PRODUCTS
    APPEND_ONLY = TRUE
    COMMENT = 'CDC stream: new rows on CLIENT_C_PRODUCTS landing table';

CREATE STREAM IF NOT EXISTS LANDING.STRM_CLIENT_C_PAYMENTS
    ON TABLE LANDING.CLIENT_C_PAYMENTS
    APPEND_ONLY = TRUE
    COMMENT = 'CDC stream: new rows on CLIENT_C_PAYMENTS landing table';

-- ---------------------------------------------------------------------------
-- Client B / Client C — JSON (VARIANT) stream
-- ---------------------------------------------------------------------------
CREATE STREAM IF NOT EXISTS LANDING.STRM_CLIENT_C_TRANSACTIONS_JSON
    ON TABLE LANDING.CLIENT_C_TRANSACTIONS_JSON
    APPEND_ONLY = TRUE
    COMMENT = 'CDC stream: new JSON transaction records loaded via Snowpipe';

-- ---------------------------------------------------------------------------
-- PRESENTATION-level streams (for downstream consumers / CDC to data lake)
-- ---------------------------------------------------------------------------
CREATE STREAM IF NOT EXISTS PRESENTATION.STRM_FCT_TRANSACTIONS
    ON TABLE PRESENTATION.FCT_TRANSACTIONS
    APPEND_ONLY = FALSE    -- Full CDC including updates (e.g., rerun corrections)
    COMMENT = 'Change stream on FCT_TRANSACTIONS for downstream CDC export';

CREATE STREAM IF NOT EXISTS PRESENTATION.STRM_DIM_CUSTOMER
    ON TABLE PRESENTATION.DIM_CUSTOMER
    APPEND_ONLY = FALSE
    COMMENT = 'Change stream on DIM_CUSTOMER for downstream SCD2 tracking';

-- ---------------------------------------------------------------------------
-- Helper: check which streams have unprocessed data
-- Run before triggering manual pipeline runs.
-- ---------------------------------------------------------------------------
SELECT stream_name,
       database_name,
       schema_name,
       SYSTEM$STREAM_HAS_DATA(stream_name) AS has_new_data,
       stale,
       stale_after
FROM   INFORMATION_SCHEMA.STREAMS
WHERE  schema_name IN ('LANDING', 'PRESENTATION')
ORDER BY schema_name, stream_name;

-- ---------------------------------------------------------------------------
-- Pattern: conditional task using stream gate
-- Tasks that consume streams should guard with SYSTEM$STREAM_HAS_DATA()
-- to avoid unnecessary warehouse spin-up on empty batches.
--
-- Example (do not execute — reference pattern):
--
--   CREATE TASK TASK_LOAD_STG_CUSTOMERS_CDC
--       WAREHOUSE    = TRANSFORM_WH
--       SCHEDULE     = '5 MINUTE'
--       WHEN         SYSTEM$STREAM_HAS_DATA('LANDING.STRM_CLIENT_A_CUSTOMERS')
--          OR SYSTEM$STREAM_HAS_DATA('LANDING.STRM_CLIENT_C_CUSTOMERS')
--       AS
--       CALL STAGING.SP_LOAD_STG_CUSTOMERS(CURRENT_TIMESTAMP()::VARCHAR);
--
-- ---------------------------------------------------------------------------

-- ---------------------------------------------------------------------------
-- Stream staleness guardrail:
-- Snowflake invalidates a stream once the offset is older than the
-- DATA_RETENTION_TIME_IN_DAYS + STALE_AFTER grace period of the source table.
-- LANDING tables have 90-day retention; streams expire at ~94 days.
-- Streams on STAGING transient tables expire at ~14 days.
-- Monitor with the query above and always consume streams within
-- DATA_RETENTION_TIME_IN_DAYS of the base table.
-- ---------------------------------------------------------------------------
