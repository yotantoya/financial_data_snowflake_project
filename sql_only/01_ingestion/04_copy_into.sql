-- =============================================================================
-- 01_ingestion / 04_copy_into.sql
-- Purpose : COPY INTO statements for all landing tables.
--           Manual / scheduled execution (not Snowpipe — see 05_snowpipe.sql).
--
-- Prerequisites:
--   - File formats created (01_file_formats.sql)
--   - Stage created and files uploaded (02_stages.sql)
--   - LANDING tables created (03_landing_ddl.sql)
--
-- For local development, upload files first via SnowSQL:
--   PUT file:///home/user/exercises/Data\ to\ load/Customer.csv
--       @RAW_STAGE/client_a/customers/ AUTO_COMPRESS=TRUE OVERWRITE=FALSE;
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;
USE SCHEMA   LANDING;
USE WAREHOUSE INGEST_WH;
USE ROLE     ROLE_LANDING_LOADER;

-- ===========================================================================
-- CLIENT A — CSV files
-- ===========================================================================

-- Customers
COPY INTO CLIENT_A_CUSTOMERS (
    customer_id, first_name, last_name, email,
    loyalty_tier, signup_source, is_active,
    _source_file, _file_row_number
)
FROM (
    SELECT
        $1,  -- customer_id
        $2,  -- first_name
        $3,  -- last_name
        $4,  -- email
        $5,  -- loyalty_tier
        $6,  -- signup_source
        $7,  -- is_active
        METADATA$FILENAME,
        METADATA$FILE_ROW_NUMBER
    FROM @RAW_STAGE/client_a/customers/
)
FILE_FORMAT = (FORMAT_NAME = 'CSV_FORMAT')
ON_ERROR    = 'CONTINUE'
FORCE       = FALSE
PURGE       = FALSE;

-- Orders
COPY INTO CLIENT_A_ORDERS (
    order_id, customer_id, order_date, order_status, channel,
    _source_file, _file_row_number
)
FROM (
    SELECT $1, $2, $3, $4, $5,
           METADATA$FILENAME, METADATA$FILE_ROW_NUMBER
    FROM @RAW_STAGE/client_a/orders/
)
FILE_FORMAT = (FORMAT_NAME = 'CSV_FORMAT')
ON_ERROR    = 'CONTINUE'
FORCE       = FALSE;

-- Products
COPY INTO CLIENT_A_PRODUCTS (
    sku, product_name, category, unit_price, currency, is_active,
    _source_file, _file_row_number
)
FROM (
    SELECT $1, $2, $3, $4, $5, $6,
           METADATA$FILENAME, METADATA$FILE_ROW_NUMBER
    FROM @RAW_STAGE/client_a/products/
)
FILE_FORMAT = (FORMAT_NAME = 'CSV_FORMAT')
ON_ERROR    = 'CONTINUE'
FORCE       = FALSE;

-- ===========================================================================
-- CLIENT A — XML Transactions (VARIANT)
-- STRIP_OUTER_ELEMENT = TRUE in XML_FORMAT means each top-level element
-- becomes a separate VARIANT row.
--
-- NOTE: XML files may contain comments and the ----- START/END OF FILE -----
-- banners present in the sample files. In production, those are stripped by
-- the upstream delivery process. For these samples, a pre-processing step
-- (sed / awk / Lambda) should remove non-XML lines before staging.
--
-- Alternative for dirty XML: load as raw text into a VARCHAR column first,
-- then use PARSE_XML() in STAGING to extract the VARIANT.
-- ===========================================================================

COPY INTO CLIENT_A_TRANSACTIONS_XML (raw_xml, _source_file, _file_row_number)
FROM (
    SELECT $1, METADATA$FILENAME, METADATA$FILE_ROW_NUMBER
    FROM @RAW_STAGE/client_a/transactions/
)
FILE_FORMAT = (FORMAT_NAME = 'XML_FORMAT')
ON_ERROR    = 'CONTINUE'
FORCE       = FALSE;

-- ===========================================================================
-- CLIENT B / C — CSV files
-- ===========================================================================

-- Customers
COPY INTO CLIENT_C_CUSTOMERS (
    customer_id, customer_name, email, segment, is_active,
    _source_file, _file_row_number
)
FROM (
    SELECT $1, $2, $3, $4, $5,
           METADATA$FILENAME, METADATA$FILE_ROW_NUMBER
    FROM @RAW_STAGE/client_b/customers/
)
FILE_FORMAT = (FORMAT_NAME = 'CSV_FORMAT')
ON_ERROR    = 'CONTINUE'
FORCE       = FALSE;

-- Orders
COPY INTO CLIENT_C_ORDERS (
    order_id, customer_id, order_date, order_status,
    _source_file, _file_row_number
)
FROM (
    SELECT $1, $2, $3, $4,
           METADATA$FILENAME, METADATA$FILE_ROW_NUMBER
    FROM @RAW_STAGE/client_b/orders/
)
FILE_FORMAT = (FORMAT_NAME = 'CSV_FORMAT')
ON_ERROR    = 'CONTINUE'
FORCE       = FALSE;

-- Products
COPY INTO CLIENT_C_PRODUCTS (
    sku, product_name, category, unit_price, currency, is_active,
    _source_file, _file_row_number
)
FROM (
    SELECT $1, $2, $3, $4, $5, $6,
           METADATA$FILENAME, METADATA$FILE_ROW_NUMBER
    FROM @RAW_STAGE/client_b/products/
)
FILE_FORMAT = (FORMAT_NAME = 'CSV_FORMAT')
ON_ERROR    = 'CONTINUE'
FORCE       = FALSE;

-- Payments
COPY INTO CLIENT_C_PAYMENTS (
    payment_id, order_id, payment_method, amount, currency, status,
    _source_file, _file_row_number
)
FROM (
    SELECT $1, $2, $3, $4, $5, $6,
           METADATA$FILENAME, METADATA$FILE_ROW_NUMBER
    FROM @RAW_STAGE/client_b/payments/
)
FILE_FORMAT = (FORMAT_NAME = 'CSV_FORMAT')
ON_ERROR    = 'CONTINUE'
FORCE       = FALSE;

-- ===========================================================================
-- CLIENT B / C — JSON Transactions (VARIANT)
-- The file is one JSON object, not an array.
-- STRIP_OUTER_ARRAY = FALSE keeps the root object intact.
-- In STAGING / EDA we use:
--   LATERAL FLATTEN(input => raw_json:transactions) to get each transaction.
-- ===========================================================================

COPY INTO CLIENT_C_TRANSACTIONS_JSON (raw_json, _source_file, _file_row_number)
FROM (
    SELECT $1, METADATA$FILENAME, METADATA$FILE_ROW_NUMBER
    FROM @RAW_STAGE/client_b/transactions/
)
FILE_FORMAT = (FORMAT_NAME = 'JSON_FORMAT')
ON_ERROR    = 'CONTINUE'
FORCE       = FALSE;

-- ===========================================================================
-- Post-load verification: check row counts and COPY_HISTORY errors
-- ===========================================================================
SELECT TABLE_NAME, ROW_COUNT
FROM   INFORMATION_SCHEMA.TABLES
WHERE  TABLE_SCHEMA = 'LANDING'
ORDER  BY TABLE_NAME;

-- Check for any errors in the most recent COPY jobs:
SELECT stage_location, file_name, row_count, row_parsed, first_error_message
FROM   TABLE(INFORMATION_SCHEMA.COPY_HISTORY(
    TABLE_NAME    => 'CLIENT_A_CUSTOMERS',
    START_TIME    => DATEADD(HOUR, -1, CURRENT_TIMESTAMP())
))
ORDER  BY last_load_time DESC;
