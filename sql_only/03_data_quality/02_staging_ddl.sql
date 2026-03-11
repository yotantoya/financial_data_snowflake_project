-- =============================================================================
-- 03_data_quality / 02_staging_ddl.sql
-- Purpose : STAGING schema tables — cleaned, typed, and DQ-flagged rows.
--           These are the input to the PRESENTATION (canonical) layer.
--           Transient tables: no fail-safe overhead. Full TIME_TRAVEL inherited
--           from schema definition (14 days).
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;
USE SCHEMA   STAGING;
USE WAREHOUSE TRANSFORM_WH;

-- ---------------------------------------------------------------------------
-- STG_CUSTOMERS — unified cleaned customers from Client A + Client B/C
-- ---------------------------------------------------------------------------
CREATE TRANSIENT TABLE IF NOT EXISTS STG_CUSTOMERS (
    -- Natural & source keys
    customer_id          VARCHAR        NOT NULL,
    client_id            VARCHAR        NOT NULL,   -- CLIENT_A or CLIENT_B

    -- Descriptive attributes (typed)
    first_name           VARCHAR,
    last_name            VARCHAR,
    full_name            VARCHAR,                   -- computed concat
    email                VARCHAR,                   -- NULL if invalid/missing
    email_valid          BOOLEAN,
    loyalty_tier         VARCHAR,                   -- normalised to enum
    segment              VARCHAR,
    signup_source        VARCHAR,
    is_active            BOOLEAN,

    -- DQ tracking
    dq_flag              BOOLEAN DEFAULT FALSE,
    dq_notes             VARCHAR,

    -- Lineage
    _source_table        VARCHAR,
    _source_file         VARCHAR,
    _file_row_number     NUMBER,
    _loaded_at           TIMESTAMP DEFAULT CURRENT_TIMESTAMP(),
    _batch_id            VARCHAR
)
COMMENT = 'Cleaned and unified customers — both clients. Input to DIM_CUSTOMER.';

-- ---------------------------------------------------------------------------
-- STG_ORDERS — unified orders from Client A + Client B/C
-- ---------------------------------------------------------------------------
CREATE TRANSIENT TABLE IF NOT EXISTS STG_ORDERS (
    order_id             VARCHAR        NOT NULL,
    customer_id          VARCHAR,
    client_id            VARCHAR        NOT NULL,
    order_date           DATE,                      -- typed from VARCHAR; NULL if blank
    order_status         VARCHAR,
    channel              VARCHAR,

    dq_flag              BOOLEAN DEFAULT FALSE,
    dq_notes             VARCHAR,
    _source_table        VARCHAR,
    _source_file         VARCHAR,
    _file_row_number     NUMBER,
    _loaded_at           TIMESTAMP DEFAULT CURRENT_TIMESTAMP(),
    _batch_id            VARCHAR
)
COMMENT = 'Cleaned and unified orders — both clients.';

-- ---------------------------------------------------------------------------
-- STG_PRODUCTS — unified products from Client A + Client B/C
-- ---------------------------------------------------------------------------
CREATE TRANSIENT TABLE IF NOT EXISTS STG_PRODUCTS (
    sku                  VARCHAR        NOT NULL,
    client_id            VARCHAR        NOT NULL,
    product_name         VARCHAR,
    category             VARCHAR,
    unit_price           NUMBER(10,2),              -- typed; negative → DQ flag or quarantine
    currency             VARCHAR(3),
    is_active            BOOLEAN,

    dq_flag              BOOLEAN DEFAULT FALSE,
    dq_notes             VARCHAR,
    _source_table        VARCHAR,
    _source_file         VARCHAR,
    _file_row_number     NUMBER,
    _loaded_at           TIMESTAMP DEFAULT CURRENT_TIMESTAMP(),
    _batch_id            VARCHAR
)
COMMENT = 'Cleaned and unified products — both clients.';

-- ---------------------------------------------------------------------------
-- STG_TRANSACTIONS — flattened from XML + JSON, cleaned, one row per txn
-- ---------------------------------------------------------------------------
CREATE TRANSIENT TABLE IF NOT EXISTS STG_TRANSACTIONS (
    transaction_id       VARCHAR        NOT NULL,
    order_id             VARCHAR,
    client_id            VARCHAR        NOT NULL,
    order_date           DATE,
    customer_id          VARCHAR,
    payment_method       VARCHAR,
    payment_amount       NUMBER(14,2),
    payment_currency     VARCHAR(3),
    is_refund            BOOLEAN        DEFAULT FALSE,
    order_status         VARCHAR,
    channel              VARCHAR,
    source_format        VARCHAR,                   -- XML or JSON

    dq_flag              BOOLEAN        DEFAULT FALSE,
    dq_notes             VARCHAR,
    _source_file         VARCHAR,
    _loaded_at           TIMESTAMP      DEFAULT CURRENT_TIMESTAMP(),
    _batch_id            VARCHAR
)
COMMENT = 'Cleaned and flattened transactions from XML (Client A) and JSON (Client B/C).';

-- ---------------------------------------------------------------------------
-- STG_ORDER_ITEMS — one row per line item per transaction
-- ---------------------------------------------------------------------------
CREATE TRANSIENT TABLE IF NOT EXISTS STG_ORDER_ITEMS (
    transaction_id       VARCHAR        NOT NULL,
    item_seq             NUMBER,                    -- position within transaction
    client_id            VARCHAR        NOT NULL,
    sku                  VARCHAR,
    description          VARCHAR,
    quantity             NUMBER,                    -- signed; negative = return line
    unit_price           NUMBER(10,2),
    line_total           NUMBER(14,2),
    currency             VARCHAR(3),
    is_refund_line       BOOLEAN        DEFAULT FALSE,

    dq_flag              BOOLEAN        DEFAULT FALSE,
    dq_notes             VARCHAR,
    _source_file         VARCHAR,
    _loaded_at           TIMESTAMP      DEFAULT CURRENT_TIMESTAMP(),
    _batch_id            VARCHAR
)
COMMENT = 'Cleaned order line items — flattened from XML and JSON.';

-- ---------------------------------------------------------------------------
-- STG_PAYMENTS — cleaned payments from Client B/C CSV
-- ---------------------------------------------------------------------------
CREATE TRANSIENT TABLE IF NOT EXISTS STG_PAYMENTS (
    payment_id           VARCHAR        NOT NULL,
    order_id             VARCHAR,
    client_id            VARCHAR        NOT NULL,
    payment_method       VARCHAR,
    amount               NUMBER(14,2),
    currency             VARCHAR(3),
    status               VARCHAR,
    is_refund            BOOLEAN        DEFAULT FALSE,

    dq_flag              BOOLEAN        DEFAULT FALSE,
    dq_notes             VARCHAR,
    _source_file         VARCHAR,
    _file_row_number     NUMBER,
    _loaded_at           TIMESTAMP      DEFAULT CURRENT_TIMESTAMP(),
    _batch_id            VARCHAR
)
COMMENT = 'Cleaned payments from Client B/C CSV.';
