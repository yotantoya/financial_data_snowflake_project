-- =============================================================================
-- 05_transformation / 04_load_fct_order_items.sql
-- Purpose : Load FCT_ORDER_ITEMS from STG_ORDER_ITEMS.
--           Resolves product_sk and date_sk. Orphan product → -1 sentinel.
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;
USE SCHEMA   PRESENTATION;
USE WAREHOUSE TRANSFORM_WH;

MERGE INTO PRESENTATION.FCT_ORDER_ITEMS tgt
USING (
    SELECT
        oi.transaction_id,
        oi.item_seq,
        oi.sku,
        -- Resolve to current product SK; -1 for unknown/missing SKU
        COALESCE(dp.product_sk, -1)         AS product_sk,
        -- Resolve date SK via FK from FCT_TRANSACTIONS
        COALESCE(
            (SELECT ft.order_date_sk
             FROM PRESENTATION.FCT_TRANSACTIONS ft
             WHERE ft.transaction_id = oi.transaction_id
               AND ft.client_sk = dcl.client_sk
             LIMIT 1),
            -1
        )                                   AS order_date_sk,
        dcl.client_sk,
        oi.quantity,
        oi.unit_price,
        oi.line_total,
        oi.currency,
        oi.is_refund_line,
        oi.dq_flag,
        oi.dq_notes,
        oi._source_file,
        oi._batch_id
    FROM STAGING.STG_ORDER_ITEMS oi
    -- Current product version
    LEFT JOIN PRESENTATION.DIM_PRODUCT dp
           ON dp.sku        = oi.sku
          AND dp.client_id  = oi.client_id
          AND dp.is_current = TRUE
    -- Client lookup
    INNER JOIN PRESENTATION.DIM_CLIENT dcl
            ON dcl.client_id = oi.client_id
) src
ON  tgt.transaction_id = src.transaction_id
AND tgt.item_seq       = src.item_seq
AND tgt.client_sk      = src.client_sk

WHEN MATCHED AND (
       COALESCE(tgt.quantity, 0)   != COALESCE(src.quantity, 0)
    OR COALESCE(tgt.line_total, 0) != COALESCE(src.line_total, 0)
) THEN UPDATE SET
    tgt.quantity      = src.quantity,
    tgt.unit_price    = src.unit_price,
    tgt.line_total    = src.line_total,
    tgt.dq_flag       = src.dq_flag,
    tgt.dq_notes      = src.dq_notes,
    tgt._loaded_at    = CURRENT_TIMESTAMP(),
    tgt._batch_id     = src._batch_id

WHEN NOT MATCHED THEN INSERT (
    transaction_id, item_seq, sku,
    product_sk, order_date_sk, client_sk,
    quantity, unit_price, line_total, currency,
    is_refund_line, dq_flag, dq_notes, _source_file, _batch_id
) VALUES (
    src.transaction_id, src.item_seq, src.sku,
    src.product_sk, src.order_date_sk, src.client_sk,
    src.quantity, src.unit_price, src.line_total, src.currency,
    src.is_refund_line, src.dq_flag, src.dq_notes, src._source_file, src._batch_id
);
