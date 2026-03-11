-- =============================================================================
-- 04_canonical_ddl / 04_dim_customer.sql
-- Purpose : DIM_CUSTOMER — SCD Type 2
--           Tracks changes to loyalty_tier, segment, email, is_active.
--           Unknown sentinel row: customer_sk = -1
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;
USE SCHEMA   PRESENTATION;
USE WAREHOUSE TRANSFORM_WH;

CREATE TABLE IF NOT EXISTS DIM_CUSTOMER (
    customer_sk      INT            NOT NULL DEFAULT SEQ_CUSTOMER_SK.NEXTVAL,

    -- Natural key + source
    customer_id      VARCHAR        NOT NULL COMMENT 'Source system customer identifier',
    client_id        VARCHAR        NOT NULL COMMENT 'CLIENT_A or CLIENT_B',

    -- Descriptive attributes
    first_name       VARCHAR,
    last_name        VARCHAR,
    full_name        VARCHAR,
    email            VARCHAR        COMMENT 'NULL if missing or invalid',
    email_valid      BOOLEAN,
    loyalty_tier     VARCHAR        COMMENT 'BRONZE|SILVER|GOLD|PLATINUM|UNKNOWN',
    segment          VARCHAR        COMMENT 'VIP|REGULAR|NEW|UNKNOWN',
    signup_source    VARCHAR,
    is_active        BOOLEAN,

    -- SCD2 tracking columns
    eff_start_date   DATE           NOT NULL COMMENT 'Date from which this version is active',
    eff_end_date     DATE           NOT NULL DEFAULT '9999-12-31' COMMENT '9999-12-31 = current',
    is_current       BOOLEAN        NOT NULL DEFAULT TRUE,

    -- DQ
    dq_flag          BOOLEAN        DEFAULT FALSE,
    dq_notes         VARCHAR,

    -- Lineage
    _source_table    VARCHAR,
    _source_file     VARCHAR,
    _loaded_at       TIMESTAMP      DEFAULT CURRENT_TIMESTAMP(),
    _batch_id        VARCHAR,

    CONSTRAINT pk_dim_customer PRIMARY KEY (customer_sk)
)
CLUSTER BY (client_id, is_current)
DATA_RETENTION_TIME_IN_DAYS = 7
COMMENT = 'Customer dimension — SCD Type 2. Tracks loyalty_tier, segment, email, is_active changes.';

-- Unknown sentinel row
INSERT INTO DIM_CUSTOMER (
    customer_sk, customer_id, client_id,
    first_name, last_name, full_name, email, email_valid,
    loyalty_tier, segment, signup_source, is_active,
    eff_start_date, eff_end_date, is_current,
    dq_flag, dq_notes
)
SELECT
    -1, 'UNKNOWN', 'UNKNOWN',
    'Unknown', 'Unknown', 'Unknown Customer', NULL, FALSE,
    'UNKNOWN', 'UNKNOWN', NULL, FALSE,
    '1900-01-01', '9999-12-31', TRUE,
    FALSE, 'Sentinel row for orphan FK resolution'
WHERE NOT EXISTS (SELECT 1 FROM DIM_CUSTOMER WHERE customer_sk = -1);
