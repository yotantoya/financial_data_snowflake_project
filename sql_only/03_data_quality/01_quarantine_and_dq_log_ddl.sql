-- =============================================================================
-- 03_data_quality / 01_quarantine_and_dq_log_ddl.sql
-- Purpose : DDL for quarantine tables (one per entity) and the central
--           DQ_VIOLATION_LOG table that records every rejected / flagged row.
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;
USE SCHEMA   STAGING;
USE WAREHOUSE TRANSFORM_WH;

-- ---------------------------------------------------------------------------
-- Central DQ Violation Log
-- Records every row-level data quality event (rejection, flag, quarantine).
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS DQ_VIOLATION_LOG (
    log_id              NUMBER AUTOINCREMENT PRIMARY KEY,
    logged_at           TIMESTAMP DEFAULT CURRENT_TIMESTAMP(),
    source_table        VARCHAR NOT NULL,
    source_file         VARCHAR,
    source_row_number   NUMBER,
    entity_type         VARCHAR,        -- CUSTOMER, ORDER, PRODUCT, TRANSACTION, PAYMENT
    natural_key         VARCHAR,        -- e.g., customer_id or transaction_id value
    client_id           VARCHAR,
    rule_id             VARCHAR NOT NULL, -- e.g., BRD-01, BRD-04
    rule_description    VARCHAR,
    field_name          VARCHAR,
    field_value         VARCHAR,
    action_taken        VARCHAR,        -- QUARANTINED, FLAGGED, SUBSTITUTED, ACCEPTED
    raw_row             VARIANT         -- full copy of the offending row for replay
)
DATA_RETENTION_TIME_IN_DAYS = 90
COMMENT = 'Central log of all data quality violations across all pipeline sources';

-- ---------------------------------------------------------------------------
-- Quarantine Tables (one per entity type)
-- Rejected rows land here for human review. These are NOT loaded into STAGING.
-- ---------------------------------------------------------------------------

CREATE TABLE IF NOT EXISTS QUARANTINE_CUSTOMERS (
    qid              NUMBER AUTOINCREMENT,
    quarantine_reason VARCHAR,
    rule_id          VARCHAR,
    -- Original columns — Client A
    customer_id      VARCHAR, first_name VARCHAR, last_name VARCHAR,
    email            VARCHAR, loyalty_tier VARCHAR, signup_source VARCHAR,
    is_active        VARCHAR, segment VARCHAR, customer_name VARCHAR,
    -- Metadata
    _client_id       VARCHAR,
    _source_file     VARCHAR,
    _file_row_number NUMBER,
    _loaded_at       TIMESTAMP DEFAULT CURRENT_TIMESTAMP()
)
DATA_RETENTION_TIME_IN_DAYS = 90;

CREATE TABLE IF NOT EXISTS QUARANTINE_ORDERS (
    qid              NUMBER AUTOINCREMENT,
    quarantine_reason VARCHAR,
    rule_id          VARCHAR,
    order_id         VARCHAR, customer_id VARCHAR,
    order_date       VARCHAR, order_status VARCHAR, channel VARCHAR,
    _client_id       VARCHAR, _source_file VARCHAR,
    _file_row_number NUMBER,  _loaded_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP()
)
DATA_RETENTION_TIME_IN_DAYS = 90;

CREATE TABLE IF NOT EXISTS QUARANTINE_PRODUCTS (
    qid              NUMBER AUTOINCREMENT,
    quarantine_reason VARCHAR,
    rule_id          VARCHAR,
    sku              VARCHAR, product_name VARCHAR, category VARCHAR,
    unit_price       VARCHAR, currency VARCHAR, is_active VARCHAR,
    _client_id       VARCHAR, _source_file VARCHAR,
    _file_row_number NUMBER,  _loaded_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP()
)
DATA_RETENTION_TIME_IN_DAYS = 90;

CREATE TABLE IF NOT EXISTS QUARANTINE_TRANSACTIONS (
    qid                NUMBER AUTOINCREMENT,
    quarantine_reason  VARCHAR,
    rule_id            VARCHAR,
    transaction_id     VARCHAR, order_id VARCHAR, order_date VARCHAR,
    customer_id        VARCHAR, payment_method VARCHAR, payment_amount VARCHAR,
    source_format      VARCHAR,
    _client_id         VARCHAR, _source_file VARCHAR,
    _loaded_at         TIMESTAMP DEFAULT CURRENT_TIMESTAMP()
)
DATA_RETENTION_TIME_IN_DAYS = 90;

CREATE TABLE IF NOT EXISTS QUARANTINE_PAYMENTS (
    qid              NUMBER AUTOINCREMENT,
    quarantine_reason VARCHAR,
    rule_id          VARCHAR,
    payment_id       VARCHAR, order_id VARCHAR, payment_method VARCHAR,
    amount           VARCHAR, currency VARCHAR, status VARCHAR,
    _client_id       VARCHAR, _source_file VARCHAR,
    _file_row_number NUMBER,  _loaded_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP()
)
DATA_RETENTION_TIME_IN_DAYS = 90;
