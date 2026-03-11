-- =============================================================================
-- 04_canonical_ddl / 05_dim_product.sql
-- Purpose : DIM_PRODUCT — SCD Type 2
--           Tracks changes to unit_price, category, is_active.
--           Unknown sentinel row: product_sk = -1
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;
USE SCHEMA   PRESENTATION;
USE WAREHOUSE TRANSFORM_WH;

CREATE TABLE IF NOT EXISTS DIM_PRODUCT (
    product_sk       INT            NOT NULL DEFAULT SEQ_PRODUCT_SK.NEXTVAL,

    sku              VARCHAR        NOT NULL,
    client_id        VARCHAR        NOT NULL,

    product_name     VARCHAR,
    category         VARCHAR,
    unit_price       NUMBER(10,2),
    currency         VARCHAR(3),
    is_active        BOOLEAN,

    -- SCD2
    eff_start_date   DATE           NOT NULL,
    eff_end_date     DATE           NOT NULL DEFAULT '9999-12-31',
    is_current       BOOLEAN        NOT NULL DEFAULT TRUE,

    dq_flag          BOOLEAN        DEFAULT FALSE,
    dq_notes         VARCHAR,

    _source_table    VARCHAR,
    _source_file     VARCHAR,
    _loaded_at       TIMESTAMP      DEFAULT CURRENT_TIMESTAMP(),
    _batch_id        VARCHAR,

    CONSTRAINT pk_dim_product PRIMARY KEY (product_sk)
)
CLUSTER BY (client_id, is_current)
DATA_RETENTION_TIME_IN_DAYS = 7
COMMENT = 'Product dimension — SCD Type 2. Tracks unit_price, category, is_active changes.';

-- Unknown sentinel
INSERT INTO DIM_PRODUCT (
    product_sk, sku, client_id, product_name, category,
    unit_price, currency, is_active,
    eff_start_date, eff_end_date, is_current, dq_flag, dq_notes
)
SELECT
    -1, 'UNKNOWN', 'UNKNOWN', 'Unknown Product', 'UNKNOWN',
    0.00, 'USD', FALSE,
    '1900-01-01', '9999-12-31', TRUE, FALSE, 'Sentinel row for orphan FK resolution'
WHERE NOT EXISTS (SELECT 1 FROM DIM_PRODUCT WHERE product_sk = -1);
