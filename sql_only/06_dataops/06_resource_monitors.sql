-- =============================================================================
-- 06_dataops / 06_resource_monitors.sql
-- Purpose : Credit-budget guardrails for all three warehouses.
--           Prevents runaway costs from infinite-loop queries or
--           forgotten warehouse auto-suspend failures.
--
-- Design:
--   INGEST_WH   : XSmall — low credit rate, Snowpipe overhead; 30-credit monthly cap
--   TRANSFORM_WH: Small  — primary ETL worker; 200-credit monthly cap
--   ANALYST_WH  : Small  — interactive queries, BI tools; 200-credit monthly cap
--   ACCOUNT-WIDE MASTER monitor at 500 credits triggers executive alert
-- =============================================================================

USE ROLE ACCOUNTADMIN;   -- Only ACCOUNTADMIN can manage resource monitors

-- ---------------------------------------------------------------------------
-- 1. Master account-wide monitor
--    This does NOT replace warehouse-level monitors; it provides a last-resort
--    hard ceiling for the entire account across all warehouses.
-- ---------------------------------------------------------------------------
CREATE RESOURCE MONITOR IF NOT EXISTS RM_ACCOUNT_MASTER
    WITH CREDIT_QUOTA   = 500
         FREQUENCY      = MONTHLY
         START_TIMESTAMP = IMMEDIATELY
    TRIGGERS
        ON 50  PERCENT DO NOTIFY           -- early-warning email
        ON 75  PERCENT DO NOTIFY           -- pre-alarm email
        ON 90  PERCENT DO NOTIFY           -- critical alert
        ON 100 PERCENT DO SUSPEND;         -- hard suspend ALL warehouses

ALTER ACCOUNT SET RESOURCE_MONITOR = RM_ACCOUNT_MASTER;

-- ---------------------------------------------------------------------------
-- 2. INGEST_WH monitor (XSmall; Snowpipe overhead + COPY INTO runs)
--    Budget: 30 credits/month
-- ---------------------------------------------------------------------------
CREATE RESOURCE MONITOR IF NOT EXISTS RM_INGEST_WH
    WITH CREDIT_QUOTA   = 30
         FREQUENCY      = MONTHLY
         START_TIMESTAMP = IMMEDIATELY
    TRIGGERS
        ON 70  PERCENT DO NOTIFY
        ON 90  PERCENT DO NOTIFY
        ON 100 PERCENT DO SUSPEND_IMMEDIATE;  -- stop immediately on breach

ALTER WAREHOUSE INGEST_WH SET RESOURCE_MONITOR = RM_INGEST_WH;

-- ---------------------------------------------------------------------------
-- 3. TRANSFORM_WH monitor (Small; daily pipeline runs + ad-hoc dev)
--    Budget: 200 credits/month
-- ---------------------------------------------------------------------------
CREATE RESOURCE MONITOR IF NOT EXISTS RM_TRANSFORM_WH
    WITH CREDIT_QUOTA   = 200
         FREQUENCY      = MONTHLY
         START_TIMESTAMP = IMMEDIATELY
    TRIGGERS
        ON 60  PERCENT DO NOTIFY
        ON 80  PERCENT DO NOTIFY
        ON 95  PERCENT DO NOTIFY
        ON 100 PERCENT DO SUSPEND_IMMEDIATE;

ALTER WAREHOUSE TRANSFORM_WH SET RESOURCE_MONITOR = RM_TRANSFORM_WH;

-- ---------------------------------------------------------------------------
-- 4. ANALYST_WH monitor (Small; BI tools + ad-hoc SQL)
--    Budget: 200 credits/month
--    Using SUSPEND (not SUSPEND_IMMEDIATE) to allow running queries to finish.
-- ---------------------------------------------------------------------------
CREATE RESOURCE MONITOR IF NOT EXISTS RM_ANALYST_WH
    WITH CREDIT_QUOTA   = 200
         FREQUENCY      = MONTHLY
         START_TIMESTAMP = IMMEDIATELY
    TRIGGERS
        ON 60  PERCENT DO NOTIFY
        ON 80  PERCENT DO NOTIFY
        ON 95  PERCENT DO NOTIFY
        ON 100 PERCENT DO SUSPEND;     -- graceful — running queries complete

ALTER WAREHOUSE ANALYST_WH SET RESOURCE_MONITOR = RM_ANALYST_WH;

-- ---------------------------------------------------------------------------
-- 5. Verification queries
-- ---------------------------------------------------------------------------

-- Current monitor definitions
SHOW RESOURCE MONITORS;

-- Current warehouse monitor assignments
SELECT  name,
        size,
        auto_suspend,
        resource_monitor,
        state
FROM    TABLE(RESULT_SCAN(LAST_QUERY_ID()))   -- pipe SHOW WAREHOUSES output
UNION ALL
SHOW WAREHOUSES;

-- Credit usage by warehouse (current month)
SELECT  warehouse_name,
        SUM(credits_used)          AS credits_used_total,
        SUM(credits_used_compute)  AS credits_compute,
        SUM(credits_used_cloud_services) AS credits_cloud_svc
FROM    SNOWFLAKE.ACCOUNT_USAGE.WAREHOUSE_METERING_HISTORY
WHERE   start_time >= DATE_TRUNC('MONTH', CURRENT_DATE())
GROUP BY 1
ORDER BY 2 DESC;

-- Resource monitor usage
SELECT  name,
        credit_quota,
        credits_used,
        ROUND(credits_used / credit_quota * 100, 1) AS pct_used,
        frequency,
        start_time,
        end_time
FROM    SNOWFLAKE.ACCOUNT_USAGE.RESOURCE_MONITORS
ORDER BY pct_used DESC;
