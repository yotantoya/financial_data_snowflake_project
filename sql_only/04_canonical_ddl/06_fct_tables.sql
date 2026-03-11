-- =============================================================================
-- 04_canonical_ddl / 06_fct_transactions.sql
-- 04_canonical_ddl / 07_fct_order_items.sql
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;
USE SCHEMA   PRESENTATION;
USE WAREHOUSE TRANSFORM_WH;

-- ===========================================================================
-- FCT_TRANSACTIONS
-- Grain: one row per financial transaction (payment event)
-- ===========================================================================
CREATE TABLE IF NOT EXISTS FCT_TRANSACTIONS (
    transaction_sk       INT            NOT NULL DEFAULT SEQ_TRANSACTION_SK.NEXTVAL,

    -- Degenerate dimensions (no dim table — stored in fact)
    transaction_id       VARCHAR        NOT NULL,
    order_id             VARCHAR,
    order_status         VARCHAR,

    -- Foreign keys to dimensions
    order_date_sk        INT            NOT NULL REFERENCES DIM_DATE(date_sk),
    customer_sk          INT            NOT NULL REFERENCES DIM_CUSTOMER(customer_sk),
    payment_method_sk    INT            NOT NULL REFERENCES DIM_PAYMENT_METHOD(payment_method_sk),
    channel_sk           INT            NOT NULL REFERENCES DIM_CHANNEL(channel_sk),
    client_sk            INT            NOT NULL REFERENCES DIM_CLIENT(client_sk),

    -- Measures
    payment_amount       NUMBER(14,2)   COMMENT 'Signed: positive=sale, negative=refund',
    payment_currency     VARCHAR(3),
    is_refund            BOOLEAN        DEFAULT FALSE,

    -- Lineage & DQ
    source_format        VARCHAR        COMMENT 'XML, JSON, CSV',
    dq_flag              BOOLEAN        DEFAULT FALSE,
    dq_notes             VARCHAR,
    _source_file         VARCHAR,
    _loaded_at           TIMESTAMP      DEFAULT CURRENT_TIMESTAMP(),
    _batch_id            VARCHAR,

    CONSTRAINT pk_fct_transactions PRIMARY KEY (transaction_sk),
    CONSTRAINT uq_fct_transactions UNIQUE (transaction_id, client_sk)
)
CLUSTER BY (order_date_sk, client_sk)
DATA_RETENTION_TIME_IN_DAYS = 7
COMMENT = 'Transaction fact — payment-level grain. One row per financial transaction.';

-- ===========================================================================
-- FCT_ORDER_ITEMS
-- Grain: one row per SKU per transaction (line item)
-- ===========================================================================
CREATE TABLE IF NOT EXISTS FCT_ORDER_ITEMS (
    order_item_sk        INT            NOT NULL DEFAULT SEQ_ORDER_ITEM_SK.NEXTVAL,

    -- Degenerate dimensions
    transaction_id       VARCHAR        NOT NULL COMMENT 'Links to FCT_TRANSACTIONS.transaction_id',
    item_seq             NUMBER         COMMENT 'Line item position within transaction',
    sku                  VARCHAR        COMMENT 'Degenerate — for convenience in queries',

    -- Foreign keys
    product_sk           INT            NOT NULL REFERENCES DIM_PRODUCT(product_sk),
    order_date_sk        INT            NOT NULL REFERENCES DIM_DATE(date_sk),
    client_sk            INT            NOT NULL REFERENCES DIM_CLIENT(client_sk),

    -- Measures
    quantity             INT            COMMENT 'Signed: negative = return line',
    unit_price           NUMBER(10,2),
    line_total           NUMBER(14,2)   COMMENT 'quantity * unit_price — signed',
    currency             VARCHAR(3),
    is_refund_line       BOOLEAN        DEFAULT FALSE,

    -- Lineage & DQ
    dq_flag              BOOLEAN        DEFAULT FALSE,
    dq_notes             VARCHAR,
    _source_file         VARCHAR,
    _loaded_at           TIMESTAMP      DEFAULT CURRENT_TIMESTAMP(),
    _batch_id            VARCHAR,

    CONSTRAINT pk_fct_order_items PRIMARY KEY (order_item_sk)
)
CLUSTER BY (order_date_sk, client_sk)
DATA_RETENTION_TIME_IN_DAYS = 7
COMMENT = 'Order items fact — product-level grain. One row per line item per transaction.';
