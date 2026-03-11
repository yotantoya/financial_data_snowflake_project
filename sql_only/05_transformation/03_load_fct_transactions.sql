-- =============================================================================
-- 05_transformation / 03_load_fct_transactions.sql
-- Purpose : Load FCT_TRANSACTIONS from STG_TRANSACTIONS.
--           Resolves all dimension surrogate keys.
--           Orphan FK → sentinel row (-1) per BRD-09.
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;
USE SCHEMA   PRESENTATION;
USE WAREHOUSE TRANSFORM_WH;

MERGE INTO PRESENTATION.FCT_TRANSACTIONS tgt
USING (
    SELECT
        stg.transaction_id,
        stg.order_id,
        stg.order_status,
        -- Resolve date SK; -1 if missing
        COALESCE(
            dd.date_sk,
            -1
        )                                                               AS order_date_sk,
        -- Resolve customer SK (current version); -1 if orphan (BRD-09)
        COALESCE(
            dc.customer_sk,
            -1
        )                                                               AS customer_sk,
        -- Resolve payment method SK; UNKNOWN if not found
        COALESCE(
            dpm.payment_method_sk,
            (SELECT payment_method_sk FROM PRESENTATION.DIM_PAYMENT_METHOD WHERE method_code = 'UNKNOWN')
        )                                                               AS payment_method_sk,
        -- Resolve channel SK; UNKNOWN if missing
        COALESCE(
            dch.channel_sk,
            (SELECT channel_sk FROM PRESENTATION.DIM_CHANNEL WHERE channel_code = 'UNKNOWN')
        )                                                               AS channel_sk,
        -- Resolve client SK
        dcl.client_sk                                                   AS client_sk,
        stg.payment_amount,
        stg.payment_currency,
        stg.is_refund,
        stg.source_format,
        stg.dq_flag,
        stg.dq_notes,
        stg._source_file,
        stg._batch_id
    FROM STAGING.STG_TRANSACTIONS stg

    -- Join to DIM_DATE
    LEFT JOIN PRESENTATION.DIM_DATE dd
           ON dd.date_sk = TO_NUMBER(TO_CHAR(stg.order_date, 'YYYYMMDD'))

    -- Join to current DIM_CUSTOMER version
    LEFT JOIN PRESENTATION.DIM_CUSTOMER dc
           ON dc.customer_id = stg.customer_id
          AND dc.client_id   = stg.client_id
          AND dc.is_current  = TRUE

    -- Join to DIM_PAYMENT_METHOD (normalise to UPPER, strip spaces)
    LEFT JOIN PRESENTATION.DIM_PAYMENT_METHOD dpm
           ON dpm.method_code = UPPER(REGEXP_REPLACE(stg.payment_method, '\\s', ''))

    -- Join to DIM_CHANNEL (order status from CSV; XML/JSON don't have channel)
    LEFT JOIN PRESENTATION.DIM_CHANNEL dch
           ON dch.channel_code = UPPER(COALESCE(NULLIF(TRIM(stg.channel),''), 'UNKNOWN'))

    -- Join to DIM_CLIENT
    INNER JOIN PRESENTATION.DIM_CLIENT dcl
            ON dcl.client_id = stg.client_id

) src
ON tgt.transaction_id = src.transaction_id
AND tgt.client_sk     = src.client_sk

-- Update if payment amount or DQ flag changed (rare; handles re-runs)
WHEN MATCHED AND (
       COALESCE(tgt.payment_amount,0)           != COALESCE(src.payment_amount,0)
    OR COALESCE(tgt.is_refund, FALSE)           != COALESCE(src.is_refund, FALSE)
    OR COALESCE(tgt.dq_flag, FALSE)             != COALESCE(src.dq_flag, FALSE)
) THEN UPDATE SET
    tgt.payment_amount    = src.payment_amount,
    tgt.is_refund         = src.is_refund,
    tgt.dq_flag           = src.dq_flag,
    tgt.dq_notes          = src.dq_notes,
    tgt._loaded_at        = CURRENT_TIMESTAMP(),
    tgt._batch_id         = src._batch_id

-- Insert new transactions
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
);
