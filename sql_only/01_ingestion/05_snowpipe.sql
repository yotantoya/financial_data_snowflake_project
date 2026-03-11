-- =============================================================================
-- 01_ingestion / 05_snowpipe.sql
-- Purpose : Snowpipe definitions for automatic, continuous ingestion from
--           S3 external stages. Triggered by S3 Event Notification → SQS.
--
-- Prerequisites:
--   - S3 external stages created (02_stages.sql, Option B)
--   - SQS queue ARN configured in bucket event notifications
--   - LANDING tables created (03_landing_ddl.sql)
--
-- After creating each pipe, run:
--   SELECT SYSTEM$PIPE_STATUS('PIPE_NAME');
-- and configure the S3 bucket Event Notification to send to the
-- SQS queue returned by:
--   SELECT SYSTEM$GET_SNOWPIPE_STATUS('PIPE_NAME')['notificationChannelName'];
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;
USE SCHEMA   LANDING;
USE ROLE     ROLE_DEPLOYER;

-- ===========================================================================
-- Client A — Customers (CSV)
-- ===========================================================================
CREATE PIPE IF NOT EXISTS PIPE_CLIENT_A_CUSTOMERS
    AUTO_INGEST = TRUE
    ERROR_INTEGRATION = PIPELINE_ALERTS
    COMMENT = 'Auto-ingest Client A customer CSV files from S3'
AS
COPY INTO CLIENT_A_CUSTOMERS (
    customer_id, first_name, last_name, email,
    loyalty_tier, signup_source, is_active,
    _source_file, _file_row_number
)
FROM (
    SELECT $1, $2, $3, $4, $5, $6, $7,
           METADATA$FILENAME, METADATA$FILE_ROW_NUMBER
    FROM @S3_CLIENT_A_CSV/customers/
)
FILE_FORMAT = (FORMAT_NAME = 'CSV_FORMAT')
ON_ERROR    = 'CONTINUE';

-- ===========================================================================
-- Client A — Orders (CSV)
-- ===========================================================================
CREATE PIPE IF NOT EXISTS PIPE_CLIENT_A_ORDERS
    AUTO_INGEST = TRUE
    ERROR_INTEGRATION = PIPELINE_ALERTS
    COMMENT = 'Auto-ingest Client A order CSV files from S3'
AS
COPY INTO CLIENT_A_ORDERS (
    order_id, customer_id, order_date, order_status, channel,
    _source_file, _file_row_number
)
FROM (
    SELECT $1, $2, $3, $4, $5,
           METADATA$FILENAME, METADATA$FILE_ROW_NUMBER
    FROM @S3_CLIENT_A_CSV/orders/
)
FILE_FORMAT = (FORMAT_NAME = 'CSV_FORMAT')
ON_ERROR    = 'CONTINUE';

-- ===========================================================================
-- Client A — Products (CSV)
-- ===========================================================================
CREATE PIPE IF NOT EXISTS PIPE_CLIENT_A_PRODUCTS
    AUTO_INGEST = TRUE
    ERROR_INTEGRATION = PIPELINE_ALERTS
    COMMENT = 'Auto-ingest Client A product CSV files from S3'
AS
COPY INTO CLIENT_A_PRODUCTS (
    sku, product_name, category, unit_price, currency, is_active,
    _source_file, _file_row_number
)
FROM (
    SELECT $1, $2, $3, $4, $5, $6,
           METADATA$FILENAME, METADATA$FILE_ROW_NUMBER
    FROM @S3_CLIENT_A_CSV/products/
)
FILE_FORMAT = (FORMAT_NAME = 'CSV_FORMAT')
ON_ERROR    = 'CONTINUE';

-- ===========================================================================
-- Client A — Transactions (XML → VARIANT)
-- ===========================================================================
CREATE PIPE IF NOT EXISTS PIPE_CLIENT_A_TRANSACTIONS_XML
    AUTO_INGEST = TRUE
    ERROR_INTEGRATION = PIPELINE_ALERTS
    COMMENT = 'Auto-ingest Client A XML transaction files from S3'
AS
COPY INTO CLIENT_A_TRANSACTIONS_XML (raw_xml, _source_file, _file_row_number)
FROM (
    SELECT $1, METADATA$FILENAME, METADATA$FILE_ROW_NUMBER
    FROM @S3_CLIENT_A_XML
)
FILE_FORMAT = (FORMAT_NAME = 'XML_FORMAT')
ON_ERROR    = 'CONTINUE';

-- ===========================================================================
-- Client B/C — Customers, Orders, Products, Payments (CSV)
-- ===========================================================================
CREATE PIPE IF NOT EXISTS PIPE_CLIENT_C_CUSTOMERS
    AUTO_INGEST = TRUE
    ERROR_INTEGRATION = PIPELINE_ALERTS
AS
COPY INTO CLIENT_C_CUSTOMERS (
    customer_id, customer_name, email, segment, is_active,
    _source_file, _file_row_number
)
FROM (
    SELECT $1, $2, $3, $4, $5,
           METADATA$FILENAME, METADATA$FILE_ROW_NUMBER
    FROM @S3_CLIENT_B_CSV/customers/
)
FILE_FORMAT = (FORMAT_NAME = 'CSV_FORMAT')
ON_ERROR    = 'CONTINUE';

CREATE PIPE IF NOT EXISTS PIPE_CLIENT_C_ORDERS
    AUTO_INGEST = TRUE
    ERROR_INTEGRATION = PIPELINE_ALERTS
AS
COPY INTO CLIENT_C_ORDERS (
    order_id, customer_id, order_date, order_status,
    _source_file, _file_row_number
)
FROM (
    SELECT $1, $2, $3, $4,
           METADATA$FILENAME, METADATA$FILE_ROW_NUMBER
    FROM @S3_CLIENT_B_CSV/orders/
)
FILE_FORMAT = (FORMAT_NAME = 'CSV_FORMAT')
ON_ERROR    = 'CONTINUE';

CREATE PIPE IF NOT EXISTS PIPE_CLIENT_C_PRODUCTS
    AUTO_INGEST = TRUE
    ERROR_INTEGRATION = PIPELINE_ALERTS
AS
COPY INTO CLIENT_C_PRODUCTS (
    sku, product_name, category, unit_price, currency, is_active,
    _source_file, _file_row_number
)
FROM (
    SELECT $1, $2, $3, $4, $5, $6,
           METADATA$FILENAME, METADATA$FILE_ROW_NUMBER
    FROM @S3_CLIENT_B_CSV/products/
)
FILE_FORMAT = (FORMAT_NAME = 'CSV_FORMAT')
ON_ERROR    = 'CONTINUE';

CREATE PIPE IF NOT EXISTS PIPE_CLIENT_C_PAYMENTS
    AUTO_INGEST = TRUE
    ERROR_INTEGRATION = PIPELINE_ALERTS
AS
COPY INTO CLIENT_C_PAYMENTS (
    payment_id, order_id, payment_method, amount, currency, status,
    _source_file, _file_row_number
)
FROM (
    SELECT $1, $2, $3, $4, $5, $6,
           METADATA$FILENAME, METADATA$FILE_ROW_NUMBER
    FROM @S3_CLIENT_B_CSV/payments/
)
FILE_FORMAT = (FORMAT_NAME = 'CSV_FORMAT')
ON_ERROR    = 'CONTINUE';

-- ===========================================================================
-- Client B/C — Transactions (JSON → VARIANT)
-- ===========================================================================
CREATE PIPE IF NOT EXISTS PIPE_CLIENT_C_TRANSACTIONS_JSON
    AUTO_INGEST = TRUE
    ERROR_INTEGRATION = PIPELINE_ALERTS
    COMMENT = 'Auto-ingest Client B/C JSON transaction files from S3'
AS
COPY INTO CLIENT_C_TRANSACTIONS_JSON (raw_json, _source_file, _file_row_number)
FROM (
    SELECT $1, METADATA$FILENAME, METADATA$FILE_ROW_NUMBER
    FROM @S3_CLIENT_B_JSON
)
FILE_FORMAT = (FORMAT_NAME = 'JSON_FORMAT')
ON_ERROR    = 'CONTINUE';

-- ===========================================================================
-- Monitoring queries
-- ===========================================================================
-- Check all pipe statuses:
SELECT SYSTEM$PIPE_STATUS('PIPE_CLIENT_A_CUSTOMERS');
SELECT SYSTEM$PIPE_STATUS('PIPE_CLIENT_A_TRANSACTIONS_XML');
SELECT SYSTEM$PIPE_STATUS('PIPE_CLIENT_C_TRANSACTIONS_JSON');

-- Pause a pipe (e.g., during maintenance):
-- ALTER PIPE PIPE_CLIENT_A_CUSTOMERS SET PIPE_EXECUTION_PAUSED = TRUE;

-- Resume:
-- ALTER PIPE PIPE_CLIENT_A_CUSTOMERS SET PIPE_EXECUTION_PAUSED = FALSE;
