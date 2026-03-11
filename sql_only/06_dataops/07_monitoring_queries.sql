-- =============================================================================
-- 06_dataops / 07_monitoring_queries.sql
-- Purpose : Operational health queries for the pipeline.
--           Designed to be run ad-hoc or scheduled via a TASK into
--           MONITORING.PIPELINE_HEALTH_LOG.
--
-- Coverage:
--   1.  DQ violation rate by client / entity / batch
--   2.  Quarantine row counts (trending)
--   3.  Pipeline latency (last successful task run)
--   4.  COPY_HISTORY error rates by file
--   5.  Snowpipe ingest status
--   6.  Task run history and error counts
--   7.  Warehouse credit consumption (daily trend)
--   8.  Stream staleness
--   9.  Staging row counts vs Landing (completeness check)
--  10.  Orphan key rate in fact tables (sentinel -1 usage)
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;
USE ROLE ROLE_ANALYST_READ;  -- monitoring schema is readable by analyst role
USE WAREHOUSE ANALYST_WH;

-- ===========================================================================
-- 1. DQ VIOLATION RATE BY CLIENT / ENTITY / BATCH
--    High rates signal upstream schema changes or source quality regressions.
-- ===========================================================================
SELECT  client_id,
        source_entity,
        batch_id,
        rule_code,
        COUNT(*)                                    AS violation_count,
        MAX(logged_at)                              AS latest_violation_at
FROM    MONITORING.DQ_VIOLATION_LOG
WHERE   logged_at >= CURRENT_DATE() - 30
GROUP BY 1,2,3,4
ORDER BY latest_violation_at DESC, violation_count DESC;

-- ---------------------------------------------------------------------------
-- DQ rate as % of total loaded rows (join to staging row counts)
-- ---------------------------------------------------------------------------
WITH staging_counts AS (
    SELECT 'CUSTOMERS' AS entity, client_id, COUNT(*) AS total_rows
    FROM   STAGING.STG_CUSTOMERS
    GROUP BY 2
    UNION ALL
    SELECT 'PRODUCTS', client_id, COUNT(*)
    FROM   STAGING.STG_PRODUCTS GROUP BY 2
    UNION ALL
    SELECT 'TRANSACTIONS', client_id, COUNT(*)
    FROM   STAGING.STG_TRANSACTIONS GROUP BY 2
    UNION ALL
    SELECT 'ORDER_ITEMS', client_id, COUNT(*)
    FROM   STAGING.STG_ORDER_ITEMS GROUP BY 2
    UNION ALL
    SELECT 'PAYMENTS', client_id, COUNT(*)
    FROM   STAGING.STG_PAYMENTS GROUP BY 2
),
violation_counts AS (
    SELECT source_entity, client_id, COUNT(*) AS violations
    FROM   MONITORING.DQ_VIOLATION_LOG
    WHERE  logged_at >= CURRENT_DATE() - 1
    GROUP BY 1,2
)
SELECT  s.entity,
        s.client_id,
        s.total_rows,
        COALESCE(v.violations, 0)               AS violations_today,
        ROUND(100.0 * COALESCE(v.violations,0) / NULLIF(s.total_rows,0), 2) AS dq_pct
FROM    staging_counts s
LEFT JOIN violation_counts v ON v.source_entity = s.entity AND v.client_id = s.client_id
ORDER BY dq_pct DESC NULLS LAST;

-- ===========================================================================
-- 2. QUARANTINE ROW COUNTS — 30-DAY TREND
-- ===========================================================================
SELECT  'CUSTOMERS'   AS entity, client_id, DATE(_loaded_at) AS load_date, COUNT(*) AS quarantined_rows
FROM    STAGING.QUARANTINE_CUSTOMERS GROUP BY 1,2,3
UNION ALL
SELECT  'PRODUCTS',    client_id, DATE(_loaded_at), COUNT(*) FROM STAGING.QUARANTINE_PRODUCTS GROUP BY 1,2,3
UNION ALL
SELECT  'TRANSACTIONS',client_id, DATE(_loaded_at), COUNT(*) FROM STAGING.QUARANTINE_TRANSACTIONS GROUP BY 1,2,3
UNION ALL
SELECT  'PAYMENTS',    client_id, DATE(_loaded_at), COUNT(*) FROM STAGING.QUARANTINE_PAYMENTS GROUP BY 1,2,3
ORDER BY entity, client_id, load_date DESC;

-- ===========================================================================
-- 3. PIPELINE LATENCY — last successful task completion time
--    A healthy pipeline should complete < 2 hours after TASK_PIPELINE_ROOT fires.
-- ===========================================================================
SELECT  name                                                    AS task_name,
        state,
        condition_text,
        last_committed_on                                       AS last_success_at,
        DATEDIFF('minute', last_committed_on, CURRENT_TIMESTAMP()) AS minutes_since_success,
        CASE
            WHEN DATEDIFF('hour', last_committed_on, CURRENT_TIMESTAMP()) > 25 THEN '🔴 STALE'
            WHEN DATEDIFF('hour', last_committed_on, CURRENT_TIMESTAMP()) > 10 THEN '🟡 DELAYED'
            ELSE '🟢 OK'
        END AS health_indicator
FROM    TABLE(INFORMATION_SCHEMA.TASK_HISTORY(
                SCHEDULED_TIME_RANGE_START => CURRENT_DATE() - 7,
                RESULT_LIMIT               => 1000
             ))
WHERE   name IN (
            'TASK_PIPELINE_ROOT',
            'TASK_LOAD_STG_CUSTOMERS','TASK_LOAD_STG_PRODUCTS',
            'TASK_LOAD_STG_TRANSACTIONS','TASK_LOAD_STG_PAYMENTS',
            'TASK_LOAD_DIM_CUSTOMER','TASK_LOAD_DIM_PRODUCT',
            'TASK_LOAD_FCT_TRANSACTIONS','TASK_LOAD_FCT_ORDER_ITEMS'
        )
ORDER BY name, last_success_at DESC;

-- ===========================================================================
-- 4. COPY_HISTORY ERROR RATES BY FILE (last 7 days)
-- ===========================================================================
SELECT  table_name,
        file_name,
        status,
        rows_loaded,
        rows_parsed,
        errors_seen,
        first_error_message,
        last_load_time
FROM    TABLE(INFORMATION_SCHEMA.COPY_HISTORY(
                TABLE_NAME        => 'CLIENT_A_TRANSACTIONS_XML',
                START_TIME        => CURRENT_TIMESTAMP() - INTERVAL '7 days'
             ))
ORDER BY last_load_time DESC;

-- Aggregate error rate across all landing tables
SELECT  table_name,
        status,
        COUNT(*)                                AS file_count,
        SUM(rows_parsed)                        AS total_rows_parsed,
        SUM(rows_loaded)                        AS total_rows_loaded,
        SUM(errors_seen)                        AS total_errors,
        ROUND(100.0 * SUM(errors_seen) / NULLIF(SUM(rows_parsed),0), 3) AS error_rate_pct
FROM    SNOWFLAKE.ACCOUNT_USAGE.COPY_HISTORY
WHERE   last_load_time >= CURRENT_DATE() - 7
  AND   table_schema = 'LANDING'
GROUP BY 1,2
ORDER BY error_rate_pct DESC NULLS LAST;

-- ===========================================================================
-- 5. SNOWPIPE INGEST STATUS
-- ===========================================================================
SELECT  SYSTEM$PIPE_STATUS('LANDING.PIPE_CLIENT_A_CUSTOMERS')      AS cust_a_status,
        SYSTEM$PIPE_STATUS('LANDING.PIPE_CLIENT_A_ORDERS')         AS ord_a_status,
        SYSTEM$PIPE_STATUS('LANDING.PIPE_CLIENT_A_PRODUCTS')       AS prod_a_status,
        SYSTEM$PIPE_STATUS('LANDING.PIPE_CLIENT_A_TRANSACTIONS_XML') AS txn_xml_status,
        SYSTEM$PIPE_STATUS('LANDING.PIPE_CLIENT_C_CUSTOMERS')      AS cust_c_status,
        SYSTEM$PIPE_STATUS('LANDING.PIPE_CLIENT_C_ORDERS')         AS ord_c_status,
        SYSTEM$PIPE_STATUS('LANDING.PIPE_CLIENT_C_PRODUCTS')       AS prod_c_status,
        SYSTEM$PIPE_STATUS('LANDING.PIPE_CLIENT_C_PAYMENTS')       AS pay_c_status,
        SYSTEM$PIPE_STATUS('LANDING.PIPE_CLIENT_C_TRANSACTIONS_JSON') AS txn_json_status;

-- Pipe error ingestion history
SELECT  pipe_name,
        file_name,
        first_error_timestamp,
        first_error,
        error_count,
        status
FROM    TABLE(INFORMATION_SCHEMA.PIPE_USAGE_HISTORY(
                DATE_RANGE_START => CURRENT_DATE() - 3,
                PIPE_NAME        => 'LANDING.PIPE_CLIENT_A_TRANSACTIONS_XML'
             ))
WHERE   status != 'Loaded'
ORDER BY first_error_timestamp DESC;

-- ===========================================================================
-- 6. TASK RUN HISTORY — last 50 executions per task, errors highlighted
-- ===========================================================================
SELECT  name                            AS task_name,
        state,
        SCHEDULED_TIME,
        QUERY_START_TIME,
        COMPLETED_TIME,
        DATEDIFF('second', QUERY_START_TIME, COMPLETED_TIME) AS duration_sec,
        RETURN_VALUE,
        ERROR_CODE,
        ERROR_MESSAGE
FROM    TABLE(INFORMATION_SCHEMA.TASK_HISTORY(
                SCHEDULED_TIME_RANGE_START => CURRENT_DATE() - 7,
                RESULT_LIMIT               => 200
             ))
WHERE   state IN ('FAILED', 'SKIPPED')
ORDER BY SCHEDULED_TIME DESC;

-- Daily task failure count by task name (alerting threshold: >0 failures)
SELECT  DATE(SCHEDULED_TIME)            AS run_date,
        name                            AS task_name,
        COUNT(CASE WHEN state='FAILED' THEN 1 END)  AS failures,
        COUNT(CASE WHEN state='SUCCEEDED' THEN 1 END) AS successes,
        COUNT(CASE WHEN state='SKIPPED' THEN 1 END) AS skipped
FROM    TABLE(INFORMATION_SCHEMA.TASK_HISTORY(
                SCHEDULED_TIME_RANGE_START => CURRENT_DATE() - 14,
                RESULT_LIMIT               => 1000
             ))
GROUP BY 1,2
ORDER BY run_date DESC, failures DESC;

-- ===========================================================================
-- 7. WAREHOUSE CREDIT CONSUMPTION — DAILY TREND (last 30 days)
-- ===========================================================================
SELECT  warehouse_name,
        DATE(start_time)                            AS usage_date,
        ROUND(SUM(credits_used), 4)                 AS daily_credits,
        ROUND(SUM(credits_used_compute), 4)         AS compute_credits,
        ROUND(SUM(credits_used_cloud_services), 4)  AS cloud_svc_credits
FROM    SNOWFLAKE.ACCOUNT_USAGE.WAREHOUSE_METERING_HISTORY
WHERE   start_time >= CURRENT_DATE() - 30
GROUP BY 1,2
ORDER BY warehouse_name, usage_date DESC;

-- ===========================================================================
-- 8. STREAM STALENESS CHECK
--    Streams that are STALE can no longer be consumed and must be recreated.
-- ===========================================================================
SELECT  s.stream_name,
        s.database_name,
        s.schema_name,
        s.stale,
        s.stale_after,
        s.comment,
        CASE WHEN s.stale THEN '🔴 STALE — must recreate'
             WHEN s.stale_after < CURRENT_TIMESTAMP() + INTERVAL '7 days' THEN '🟡 EXPIRING SOON'
             ELSE '🟢 OK'
        END AS staleness_indicator
FROM    INFORMATION_SCHEMA.STREAMS s
ORDER BY s.stale DESC, s.stale_after ASC;

-- ===========================================================================
-- 9. STAGING vs LANDING COMPLETENESS CHECK
--    Detects rows that were loaded to LANDING but never promoted to STAGING.
--    Gaps indicate COPY INTO failures or DQ quarantine volume spikes.
-- ===========================================================================
WITH landing_counts AS (
    SELECT 'CLIENT_A_CUSTOMERS' AS source, COUNT(*) AS landing_rows FROM LANDING.CLIENT_A_CUSTOMERS
    UNION ALL SELECT 'CLIENT_A_ORDERS',     COUNT(*) FROM LANDING.CLIENT_A_ORDERS
    UNION ALL SELECT 'CLIENT_A_PRODUCTS',   COUNT(*) FROM LANDING.CLIENT_A_PRODUCTS
    UNION ALL SELECT 'CLIENT_C_CUSTOMERS',  COUNT(*) FROM LANDING.CLIENT_C_CUSTOMERS
    UNION ALL SELECT 'CLIENT_C_ORDERS',     COUNT(*) FROM LANDING.CLIENT_C_ORDERS
    UNION ALL SELECT 'CLIENT_C_PRODUCTS',   COUNT(*) FROM LANDING.CLIENT_C_PRODUCTS
    UNION ALL SELECT 'CLIENT_C_PAYMENTS',   COUNT(*) FROM LANDING.CLIENT_C_PAYMENTS
),
staging_counts AS (
    SELECT 'CLIENT_A_CUSTOMERS' AS source, COUNT(*) AS staging_rows FROM STAGING.STG_CUSTOMERS WHERE client_id='CLIENT_A'
    UNION ALL SELECT 'CLIENT_A_ORDERS',   COUNT(*) FROM STAGING.STG_ORDERS WHERE client_id='CLIENT_A'
    UNION ALL SELECT 'CLIENT_A_PRODUCTS', COUNT(*) FROM STAGING.STG_PRODUCTS WHERE client_id='CLIENT_A'
    UNION ALL SELECT 'CLIENT_C_CUSTOMERS',COUNT(*) FROM STAGING.STG_CUSTOMERS WHERE client_id='CLIENT_B'
    UNION ALL SELECT 'CLIENT_C_ORDERS',   COUNT(*) FROM STAGING.STG_ORDERS WHERE client_id='CLIENT_B'
    UNION ALL SELECT 'CLIENT_C_PRODUCTS', COUNT(*) FROM STAGING.STG_PRODUCTS WHERE client_id='CLIENT_B'
    UNION ALL SELECT 'CLIENT_C_PAYMENTS', COUNT(*) FROM STAGING.STG_PAYMENTS WHERE client_id='CLIENT_B'
)
SELECT  l.source,
        l.landing_rows,
        COALESCE(s.staging_rows, 0)                     AS staging_rows,
        l.landing_rows - COALESCE(s.staging_rows, 0)   AS unprocessed_rows,
        ROUND(100.0 * COALESCE(s.staging_rows,0) / NULLIF(l.landing_rows,0), 1) AS promotion_pct
FROM    landing_counts l
LEFT JOIN staging_counts s ON s.source = l.source
ORDER BY unprocessed_rows DESC;

-- ===========================================================================
-- 10. ORPHAN KEY RATE IN FACT TABLES (sentinel -1 usage)
--     High orphan rates indicate referential integrity problems.
--     Acceptable threshold: < 0.1% for customer_sk; < 0.5% for product_sk.
-- ===========================================================================
SELECT
    'FCT_TRANSACTIONS'                          AS fact_table,
    COUNT(*)                                    AS total_rows,
    SUM(CASE WHEN customer_sk = -1 THEN 1 ELSE 0 END)        AS orphan_customer,
    SUM(CASE WHEN payment_method_sk = -1 THEN 1 ELSE 0 END)  AS orphan_payment_method,
    SUM(CASE WHEN channel_sk = -1 THEN 1 ELSE 0 END)         AS orphan_channel,
    SUM(CASE WHEN order_date_sk = -1 THEN 1 ELSE 0 END)      AS orphan_date,
    ROUND(100.0 * SUM(CASE WHEN customer_sk=-1 THEN 1 ELSE 0 END) / NULLIF(COUNT(*),0), 3) AS orphan_cust_pct
FROM PRESENTATION.FCT_TRANSACTIONS
UNION ALL
SELECT
    'FCT_ORDER_ITEMS',
    COUNT(*),
    NULL, NULL, NULL,
    SUM(CASE WHEN order_date_sk = -1 THEN 1 ELSE 0 END),
    NULL
FROM PRESENTATION.FCT_ORDER_ITEMS;

-- ===========================================================================
-- SUMMARY DASHBOARD VIEW (optional: create as a VIEW in MONITORING schema)
-- ===========================================================================
CREATE OR REPLACE VIEW MONITORING.V_PIPELINE_HEALTH AS
SELECT
    'LAST_TASK_RUN'      AS metric,
    MAX(COMPLETED_TIME)::VARCHAR AS value
FROM TABLE(INFORMATION_SCHEMA.TASK_HISTORY(
         SCHEDULED_TIME_RANGE_START => CURRENT_DATE() - 1, RESULT_LIMIT => 100))
WHERE name = 'TASK_LOAD_FCT_ORDER_ITEMS' AND state = 'SUCCEEDED'
UNION ALL
SELECT 'DQ_VIOLATIONS_TODAY',
       COUNT(*)::VARCHAR
FROM MONITORING.DQ_VIOLATION_LOG WHERE logged_at >= CURRENT_DATE()
UNION ALL
SELECT 'QUARANTINE_ROWS_TODAY',
       (SELECT SUM(cnt) FROM (
           SELECT COUNT(*) AS cnt FROM STAGING.QUARANTINE_CUSTOMERS WHERE _loaded_at >= CURRENT_DATE()
           UNION ALL SELECT COUNT(*) FROM STAGING.QUARANTINE_TRANSACTIONS WHERE _loaded_at >= CURRENT_DATE()
           UNION ALL SELECT COUNT(*) FROM STAGING.QUARANTINE_PAYMENTS WHERE _loaded_at >= CURRENT_DATE()
       ) x)::VARCHAR
UNION ALL
SELECT 'FCT_TRANSACTIONS_TOTAL', COUNT(*)::VARCHAR FROM PRESENTATION.FCT_TRANSACTIONS
UNION ALL
SELECT 'FCT_ORDER_ITEMS_TOTAL',  COUNT(*)::VARCHAR FROM PRESENTATION.FCT_ORDER_ITEMS;
