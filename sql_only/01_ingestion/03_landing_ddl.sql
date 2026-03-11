-- =============================================================================
-- 01_ingestion / 03_landing_ddl.sql
-- Purpose : Raw LANDING tables — one per source file / format.
--           All columns typed as VARCHAR / VARIANT to preserve raw fidelity.
--           Metadata columns (_loaded_at, _source_file, _file_row_number)
--           added for lineage and replay.
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;
USE SCHEMA   LANDING;
USE WAREHOUSE INGEST_WH;

-- ===========================================================================
-- CLIENT A — CSV
-- ===========================================================================

CREATE TABLE IF NOT EXISTS CLIENT_A_CUSTOMERS (
    customer_id      VARCHAR,
    first_name       VARCHAR,
    last_name        VARCHAR,
    email            VARCHAR,
    loyalty_tier     VARCHAR,
    signup_source    VARCHAR,
    is_active        VARCHAR,
    -- Metadata
    _loaded_at       TIMESTAMP DEFAULT CURRENT_TIMESTAMP(),
    _source_file     VARCHAR,
    _file_row_number NUMBER
)
DATA_RETENTION_TIME_IN_DAYS = 90
COMMENT = 'Raw Client A customers from CSV. No transformations applied.';

CREATE TABLE IF NOT EXISTS CLIENT_A_ORDERS (
    order_id         VARCHAR,
    customer_id      VARCHAR,
    order_date       VARCHAR,   -- VARCHAR — some rows are blank; typed in STAGING
    order_status     VARCHAR,
    channel          VARCHAR,
    -- Metadata
    _loaded_at       TIMESTAMP DEFAULT CURRENT_TIMESTAMP(),
    _source_file     VARCHAR,
    _file_row_number NUMBER
)
DATA_RETENTION_TIME_IN_DAYS = 90
COMMENT = 'Raw Client A orders from CSV.';

CREATE TABLE IF NOT EXISTS CLIENT_A_PRODUCTS (
    sku              VARCHAR,
    product_name     VARCHAR,
    category         VARCHAR,
    unit_price       VARCHAR,   -- VARCHAR — some rows have -9.99; typed in STAGING
    currency         VARCHAR,
    is_active        VARCHAR,
    -- Metadata
    _loaded_at       TIMESTAMP DEFAULT CURRENT_TIMESTAMP(),
    _source_file     VARCHAR,
    _file_row_number NUMBER
)
DATA_RETENTION_TIME_IN_DAYS = 90
COMMENT = 'Raw Client A products from CSV.';

-- ===========================================================================
-- CLIENT A — XML (VARIANT)
-- ===========================================================================
-- The entire XML document is stored as a single VARIANT value per file.
-- Each row = one file. Individual <Transaction> elements are extracted
-- via XMLGET + LATERAL FLATTEN in the EDA and STAGING layers.
-- ===========================================================================

CREATE TABLE IF NOT EXISTS CLIENT_A_TRANSACTIONS_XML (
    raw_xml          VARIANT,   -- full parsed XML document
    -- Metadata
    _loaded_at       TIMESTAMP DEFAULT CURRENT_TIMESTAMP(),
    _source_file     VARCHAR,
    _file_row_number NUMBER
)
DATA_RETENTION_TIME_IN_DAYS = 90
COMMENT = 'Raw Client A XML transaction files. One row per file. Use XMLGET to query.';

-- ===========================================================================
-- CLIENT B / C — CSV
-- ===========================================================================

CREATE TABLE IF NOT EXISTS CLIENT_C_CUSTOMERS (
    customer_id      VARCHAR,
    customer_name    VARCHAR,
    email            VARCHAR,
    segment          VARCHAR,
    is_active        VARCHAR,
    -- Metadata
    _loaded_at       TIMESTAMP DEFAULT CURRENT_TIMESTAMP(),
    _source_file     VARCHAR,
    _file_row_number NUMBER
)
DATA_RETENTION_TIME_IN_DAYS = 90
COMMENT = 'Raw Client B/C customers from CSV. File header says clientC.';

CREATE TABLE IF NOT EXISTS CLIENT_C_ORDERS (
    order_id         VARCHAR,
    customer_id      VARCHAR,
    order_date       VARCHAR,
    order_status     VARCHAR,
    -- Metadata
    _loaded_at       TIMESTAMP DEFAULT CURRENT_TIMESTAMP(),
    _source_file     VARCHAR,
    _file_row_number NUMBER
)
DATA_RETENTION_TIME_IN_DAYS = 90
COMMENT = 'Raw Client B/C orders from CSV.';

CREATE TABLE IF NOT EXISTS CLIENT_C_PRODUCTS (
    sku              VARCHAR,
    product_name     VARCHAR,
    category         VARCHAR,
    unit_price       VARCHAR,
    currency         VARCHAR,
    is_active        VARCHAR,
    -- Metadata
    _loaded_at       TIMESTAMP DEFAULT CURRENT_TIMESTAMP(),
    _source_file     VARCHAR,
    _file_row_number NUMBER
)
DATA_RETENTION_TIME_IN_DAYS = 90
COMMENT = 'Raw Client B/C products from CSV.';

CREATE TABLE IF NOT EXISTS CLIENT_C_PAYMENTS (
    payment_id       VARCHAR,
    order_id         VARCHAR,
    payment_method   VARCHAR,
    amount           VARCHAR,
    currency         VARCHAR,
    status           VARCHAR,
    -- Metadata
    _loaded_at       TIMESTAMP DEFAULT CURRENT_TIMESTAMP(),
    _source_file     VARCHAR,
    _file_row_number NUMBER
)
DATA_RETENTION_TIME_IN_DAYS = 90
COMMENT = 'Raw Client B/C payments from CSV.';

-- ===========================================================================
-- CLIENT B / C — JSON (VARIANT)
-- ===========================================================================

CREATE TABLE IF NOT EXISTS CLIENT_C_TRANSACTIONS_JSON (
    raw_json         VARIANT,   -- entire JSON document {client, batchTimestamp, transactions: [...]}
    -- Metadata
    _loaded_at       TIMESTAMP DEFAULT CURRENT_TIMESTAMP(),
    _source_file     VARCHAR,
    _file_row_number NUMBER
)
DATA_RETENTION_TIME_IN_DAYS = 90
COMMENT = 'Raw Client B/C JSON transaction file. One row per file. Use FLATTEN to query.';
