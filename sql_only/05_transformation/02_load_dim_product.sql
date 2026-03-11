-- =============================================================================
-- 05_transformation / 02_load_dim_product.sql
-- Purpose : SCD Type 2 MERGE for DIM_PRODUCT.
--           Tracks changes to: unit_price, category, is_active.
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;
USE SCHEMA   PRESENTATION;
USE WAREHOUSE TRANSFORM_WH;

-- Step 1: Expire rows where SCD-2 attributes changed
UPDATE PRESENTATION.DIM_PRODUCT tgt
SET
    eff_end_date = CURRENT_DATE() - 1,
    is_current   = FALSE
FROM STAGING.STG_PRODUCTS src
WHERE tgt.sku         = src.sku
  AND tgt.client_id   = src.client_id
  AND tgt.is_current  = TRUE
  AND (
       COALESCE(tgt.unit_price::VARCHAR, 'NULL') != COALESCE(src.unit_price::VARCHAR, 'NULL')
    OR COALESCE(tgt.category, 'NULL')            != COALESCE(src.category, 'NULL')
    OR tgt.is_active                             != src.is_active
  );

-- Step 2: Insert new versions
INSERT INTO PRESENTATION.DIM_PRODUCT (
    sku, client_id, product_name, category,
    unit_price, currency, is_active,
    eff_start_date, eff_end_date, is_current,
    dq_flag, dq_notes,
    _source_table, _source_file, _batch_id
)
SELECT
    src.sku,
    src.client_id,
    COALESCE(NULLIF(src.product_name,''), 'Unknown Product'),
    COALESCE(NULLIF(src.category,''),     'Unknown'),
    src.unit_price,
    COALESCE(NULLIF(src.currency,''), 'USD'),
    src.is_active,
    CURRENT_DATE(),
    '9999-12-31',
    TRUE,
    src.dq_flag,
    src.dq_notes,
    src._source_table,
    src._source_file,
    src._batch_id
FROM STAGING.STG_PRODUCTS src
WHERE NOT EXISTS (
    SELECT 1 FROM PRESENTATION.DIM_PRODUCT tgt
    WHERE tgt.sku           = src.sku
      AND tgt.client_id     = src.client_id
      AND tgt.is_current    = TRUE
      AND COALESCE(tgt.unit_price::VARCHAR,'NULL') = COALESCE(src.unit_price::VARCHAR,'NULL')
      AND COALESCE(tgt.category,'NULL')            = COALESCE(src.category,'NULL')
      AND tgt.is_active = src.is_active
);
