-- =============================================================================
-- 06_dataops / 04_tasks.sql
-- Purpose : Snowflake Tasks for orchestrating the pipeline.
--           Task dependency chain:
--
--   TASK_INGEST_LANDING (manual/cron trigger)
--       → TASK_LOAD_STG_CUSTOMERS
--       → TASK_LOAD_STG_PRODUCTS
--       → TASK_LOAD_STG_TRANSACTIONS
--       → TASK_LOAD_STG_PAYMENTS
--       → TASK_LOAD_DIM_CUSTOMER
--       → TASK_LOAD_DIM_PRODUCT
--       → TASK_LOAD_FCT_TRANSACTIONS
--       → TASK_LOAD_FCT_ORDER_ITEMS
--       → TASK_MONITORING_DQ_SUMMARY (runs last — report on the batch)
--
--   All tasks use TRANSFORM_WH and ERROR_INTEGRATION for alerting.
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;
USE ROLE SYSADMIN;
USE WAREHOUSE TRANSFORM_WH;

-- ---------------------------------------------------------------------------
-- Root task: triggers at 06:00 UTC daily
-- In production: triggered by Snowpipe completion event or external orchestrator
-- ---------------------------------------------------------------------------
CREATE TASK IF NOT EXISTS TASK_PIPELINE_ROOT
    WAREHOUSE = TRANSFORM_WH
    SCHEDULE  = 'USING CRON 0 6 * * * UTC'
    ERROR_INTEGRATION = PIPELINE_ALERTS
    COMMENT   = 'Root task — triggers staging load chain daily at 06:00 UTC'
AS
    SELECT CURRENT_TIMESTAMP();  -- No-op; just signals child tasks to start

-- ---------------------------------------------------------------------------
-- Stage 1: Load staging tables (can run in parallel after root)
-- ---------------------------------------------------------------------------
CREATE TASK IF NOT EXISTS TASK_LOAD_STG_CUSTOMERS
    WAREHOUSE = TRANSFORM_WH
    AFTER TASK_PIPELINE_ROOT
    ERROR_INTEGRATION = PIPELINE_ALERTS
AS
    CALL STAGING.SP_LOAD_STG_CUSTOMERS(TO_CHAR(CURRENT_TIMESTAMP(), 'YYYYMMDD_HH24MISS'));

CREATE TASK IF NOT EXISTS TASK_LOAD_STG_PRODUCTS
    WAREHOUSE = TRANSFORM_WH
    AFTER TASK_PIPELINE_ROOT
    ERROR_INTEGRATION = PIPELINE_ALERTS
AS
    CALL STAGING.SP_LOAD_STG_PRODUCTS(TO_CHAR(CURRENT_TIMESTAMP(), 'YYYYMMDD_HH24MISS'));

CREATE TASK IF NOT EXISTS TASK_LOAD_STG_TRANSACTIONS
    WAREHOUSE = TRANSFORM_WH
    AFTER TASK_PIPELINE_ROOT
    ERROR_INTEGRATION = PIPELINE_ALERTS
AS
    CALL STAGING.SP_LOAD_STG_TRANSACTIONS(TO_CHAR(CURRENT_TIMESTAMP(), 'YYYYMMDD_HH24MISS'));

CREATE TASK IF NOT EXISTS TASK_LOAD_STG_PAYMENTS
    WAREHOUSE = TRANSFORM_WH
    AFTER TASK_PIPELINE_ROOT
    ERROR_INTEGRATION = PIPELINE_ALERTS
AS
    CALL STAGING.SP_LOAD_STG_PAYMENTS(TO_CHAR(CURRENT_TIMESTAMP(), 'YYYYMMDD_HH24MISS'));

-- ---------------------------------------------------------------------------
-- Stage 2: Load dimension tables (after staging)
-- ---------------------------------------------------------------------------
CREATE TASK IF NOT EXISTS TASK_LOAD_DIM_CUSTOMER
    WAREHOUSE = TRANSFORM_WH
    AFTER TASK_LOAD_STG_CUSTOMERS
    ERROR_INTEGRATION = PIPELINE_ALERTS
AS
BEGIN
    USE SCHEMA PRESENTATION;
    EXECUTE IMMEDIATE 'CALL STAGING.SP_LOAD_STG_CUSTOMERS(CURRENT_TIMESTAMP()::VARCHAR)';
    -- dim load inline (see 05_transformation/01_load_dim_customer.sql):
    UPDATE PRESENTATION.DIM_CUSTOMER tgt
    SET eff_end_date = CURRENT_DATE() - 1, is_current = FALSE
    FROM STAGING.STG_CUSTOMERS src
    WHERE tgt.customer_id = src.customer_id AND tgt.client_id = src.client_id
      AND tgt.is_current = TRUE
      AND (COALESCE(tgt.loyalty_tier,'NULL') != COALESCE(src.loyalty_tier,'NULL')
        OR COALESCE(tgt.email,'NULL') != COALESCE(src.email,'NULL')
        OR tgt.is_active != src.is_active);

    INSERT INTO PRESENTATION.DIM_CUSTOMER (
        customer_id, client_id, first_name, last_name, full_name,
        email, email_valid, loyalty_tier, segment, signup_source, is_active,
        eff_start_date, eff_end_date, is_current, dq_flag, dq_notes,
        _source_table, _source_file, _batch_id
    )
    SELECT
        customer_id, client_id, first_name, last_name, full_name,
        email, email_valid,
        COALESCE(NULLIF(loyalty_tier,''),'UNKNOWN'), COALESCE(NULLIF(segment,''),'UNKNOWN'),
        signup_source, is_active,
        CURRENT_DATE(), '9999-12-31', TRUE, dq_flag, dq_notes,
        _source_table, _source_file, _batch_id
    FROM STAGING.STG_CUSTOMERS src
    WHERE NOT EXISTS (
        SELECT 1 FROM PRESENTATION.DIM_CUSTOMER tgt
        WHERE tgt.customer_id = src.customer_id AND tgt.client_id = src.client_id
          AND tgt.is_current = TRUE
          AND COALESCE(tgt.loyalty_tier,'NULL') = COALESCE(src.loyalty_tier,'NULL')
          AND COALESCE(tgt.email,'NULL') = COALESCE(src.email,'NULL')
          AND tgt.is_active = src.is_active
    );
END;

CREATE TASK IF NOT EXISTS TASK_LOAD_DIM_PRODUCT
    WAREHOUSE = TRANSFORM_WH
    AFTER TASK_LOAD_STG_PRODUCTS
    ERROR_INTEGRATION = PIPELINE_ALERTS
AS
BEGIN
    -- Step 1: expire changed rows
    UPDATE PRESENTATION.DIM_PRODUCT tgt
    SET eff_end_date = CURRENT_DATE() - 1, is_current = FALSE
    FROM STAGING.STG_PRODUCTS src
    WHERE tgt.sku = src.sku AND tgt.client_id = src.client_id AND tgt.is_current = TRUE
      AND (COALESCE(tgt.unit_price::VARCHAR,'NULL') != COALESCE(src.unit_price::VARCHAR,'NULL')
        OR COALESCE(tgt.category,'NULL') != COALESCE(src.category,'NULL')
        OR tgt.is_active != src.is_active);
    -- Step 2: insert new versions
    INSERT INTO PRESENTATION.DIM_PRODUCT (
        sku, client_id, product_name, category, unit_price, currency,
        is_active, eff_start_date, eff_end_date, is_current,
        dq_flag, dq_notes, _source_table, _source_file, _batch_id
    )
    SELECT sku, client_id, COALESCE(NULLIF(product_name,''),'Unknown Product'),
           COALESCE(NULLIF(category,''),'Unknown'), unit_price,
           COALESCE(NULLIF(currency,''),'USD'), is_active,
           CURRENT_DATE(), '9999-12-31', TRUE,
           dq_flag, dq_notes, _source_table, _source_file, _batch_id
    FROM STAGING.STG_PRODUCTS src
    WHERE NOT EXISTS (
        SELECT 1 FROM PRESENTATION.DIM_PRODUCT tgt
        WHERE tgt.sku = src.sku AND tgt.client_id = src.client_id AND tgt.is_current = TRUE
          AND COALESCE(tgt.unit_price::VARCHAR,'NULL') = COALESCE(src.unit_price::VARCHAR,'NULL')
          AND COALESCE(tgt.category,'NULL') = COALESCE(src.category,'NULL')
    );
END;

-- ---------------------------------------------------------------------------
-- Stage 3: Load fact tables
-- ---------------------------------------------------------------------------
CREATE TASK IF NOT EXISTS TASK_LOAD_FCT_TRANSACTIONS
    WAREHOUSE = TRANSFORM_WH
    AFTER TASK_LOAD_DIM_CUSTOMER, TASK_LOAD_STG_TRANSACTIONS, TASK_LOAD_STG_PAYMENTS
    ERROR_INTEGRATION = PIPELINE_ALERTS
AS
    EXECUTE IMMEDIATE '
    MERGE INTO PRESENTATION.FCT_TRANSACTIONS tgt USING (
        SELECT stg.transaction_id, stg.order_id, stg.order_status,
               COALESCE(dd.date_sk,-1) AS order_date_sk,
               COALESCE(dc.customer_sk,-1) AS customer_sk,
               COALESCE(dpm.payment_method_sk,
                   (SELECT payment_method_sk FROM PRESENTATION.DIM_PAYMENT_METHOD WHERE method_code=''UNKNOWN'')
               ) AS payment_method_sk,
               COALESCE(dch.channel_sk,
                   (SELECT channel_sk FROM PRESENTATION.DIM_CHANNEL WHERE channel_code=''UNKNOWN'')
               ) AS channel_sk,
               dcl.client_sk,
               stg.payment_amount, stg.payment_currency, stg.is_refund,
               stg.source_format, stg.dq_flag, stg.dq_notes, stg._source_file, stg._batch_id
        FROM STAGING.STG_TRANSACTIONS stg
        LEFT JOIN PRESENTATION.DIM_DATE dd ON dd.date_sk = TO_NUMBER(TO_CHAR(stg.order_date,''YYYYMMDD''))
        LEFT JOIN PRESENTATION.DIM_CUSTOMER dc ON dc.customer_id = stg.customer_id AND dc.client_id = stg.client_id AND dc.is_current = TRUE
        LEFT JOIN PRESENTATION.DIM_PAYMENT_METHOD dpm ON dpm.method_code = UPPER(REGEXP_REPLACE(stg.payment_method,''\\s'',''''))
        LEFT JOIN PRESENTATION.DIM_CHANNEL dch ON dch.channel_code = UPPER(COALESCE(NULLIF(TRIM(stg.channel),''''),''UNKNOWN''))
        INNER JOIN PRESENTATION.DIM_CLIENT dcl ON dcl.client_id = stg.client_id
    ) src ON tgt.transaction_id = src.transaction_id AND tgt.client_sk = src.client_sk
    WHEN NOT MATCHED THEN INSERT (
        transaction_id, order_id, order_status,
        order_date_sk, customer_sk, payment_method_sk, channel_sk, client_sk,
        payment_amount, payment_currency, is_refund,
        source_format, dq_flag, dq_notes, _source_file, _batch_id
    ) VALUES (
        src.transaction_id, src.order_id, src.order_status,
        src.order_date_sk, src.customer_sk, src.payment_method_sk, src.channel_sk, src.client_sk,
        src.payment_amount, src.payment_currency, src.is_refund,
        src.source_format, src.dq_flag, src.dq_notes, src._source_file, src._batch_id
    )';

CREATE TASK IF NOT EXISTS TASK_LOAD_FCT_ORDER_ITEMS
    WAREHOUSE = TRANSFORM_WH
    AFTER TASK_LOAD_FCT_TRANSACTIONS, TASK_LOAD_DIM_PRODUCT
    ERROR_INTEGRATION = PIPELINE_ALERTS
AS
    EXECUTE IMMEDIATE '
    MERGE INTO PRESENTATION.FCT_ORDER_ITEMS tgt USING (
        SELECT oi.transaction_id, oi.item_seq, oi.sku,
               COALESCE(dp.product_sk,-1) AS product_sk,
               COALESCE((SELECT ft.order_date_sk FROM PRESENTATION.FCT_TRANSACTIONS ft
                         WHERE ft.transaction_id = oi.transaction_id AND ft.client_sk = dcl.client_sk LIMIT 1),-1) AS order_date_sk,
               dcl.client_sk,
               oi.quantity, oi.unit_price, oi.line_total, oi.currency,
               oi.is_refund_line, oi.dq_flag, oi.dq_notes, oi._source_file, oi._batch_id
        FROM STAGING.STG_ORDER_ITEMS oi
        LEFT JOIN PRESENTATION.DIM_PRODUCT dp ON dp.sku = oi.sku AND dp.client_id = oi.client_id AND dp.is_current = TRUE
        INNER JOIN PRESENTATION.DIM_CLIENT dcl ON dcl.client_id = oi.client_id
    ) src ON tgt.transaction_id = src.transaction_id AND tgt.item_seq = src.item_seq AND tgt.client_sk = src.client_sk
    WHEN NOT MATCHED THEN INSERT (
        transaction_id, item_seq, sku, product_sk, order_date_sk, client_sk,
        quantity, unit_price, line_total, currency,
        is_refund_line, dq_flag, dq_notes, _source_file, _batch_id
    ) VALUES (
        src.transaction_id, src.item_seq, src.sku, src.product_sk, src.order_date_sk, src.client_sk,
        src.quantity, src.unit_price, src.line_total, src.currency,
        src.is_refund_line, src.dq_flag, src.dq_notes, src._source_file, src._batch_id
    )';

-- ---------------------------------------------------------------------------
-- Enable all tasks (tasks are SUSPENDED by default after CREATE)
-- ---------------------------------------------------------------------------
ALTER TASK TASK_LOAD_FCT_ORDER_ITEMS     RESUME;
ALTER TASK TASK_LOAD_FCT_TRANSACTIONS    RESUME;
ALTER TASK TASK_LOAD_DIM_CUSTOMER        RESUME;
ALTER TASK TASK_LOAD_DIM_PRODUCT         RESUME;
ALTER TASK TASK_LOAD_STG_CUSTOMERS       RESUME;
ALTER TASK TASK_LOAD_STG_PRODUCTS        RESUME;
ALTER TASK TASK_LOAD_STG_TRANSACTIONS    RESUME;
ALTER TASK TASK_LOAD_STG_PAYMENTS        RESUME;
ALTER TASK TASK_PIPELINE_ROOT            RESUME;  -- Enable root last
