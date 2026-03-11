-- =============================================================================
-- 01_ingestion / 02_stages.sql
-- Purpose : Stage definitions for local development (internal) and
--           production (S3 external). Both patterns are provided and documented.
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;
USE SCHEMA   LANDING;
USE ROLE     ROLE_DEPLOYER;

-- ===========================================================================
-- OPTION A: Internal Stage (development / local files)
-- ===========================================================================
-- Use when files are uploaded from a developer workstation or CI runner via:
--   PUT file:///local/path/Customer.csv @RAW_STAGE/client_a/customers/ AUTO_COMPRESS=TRUE;
-- Requires SnowSQL CLI or Snowflake Connector for Python (PUT is not available
-- from Snowsight UI for all file types).

CREATE STAGE IF NOT EXISTS RAW_STAGE
    DIRECTORY = (ENABLE = TRUE)
    COMMENT   = 'Internal stage — development use only. Do not use in production.';

-- Stage sub-paths are virtual (prefixes); no sub-stage creation needed.
-- Convention:
--   @RAW_STAGE/client_a/customers/
--   @RAW_STAGE/client_a/orders/
--   @RAW_STAGE/client_a/products/
--   @RAW_STAGE/client_a/transactions/   (XML files)
--   @RAW_STAGE/client_b/customers/
--   @RAW_STAGE/client_b/orders/
--   @RAW_STAGE/client_b/products/
--   @RAW_STAGE/client_b/payments/
--   @RAW_STAGE/client_b/transactions/   (JSON file)

-- List stage contents (verify uploads):
-- LIST @RAW_STAGE/client_a/;

-- ===========================================================================
-- OPTION B: S3 External Stage (production)
-- ===========================================================================
-- Prerequisites:
--   1. Create IAM role in AWS with S3 read permissions.
--   2. Create STORAGE_INTEGRATION in Snowflake (requires ACCOUNTADMIN).
--   3. Configure the IAM role trust policy with Snowflake's AWS account
--      (obtained from DESC INTEGRATION S3_INTEGRATION).
-- ===========================================================================

/*
-- Step 1: Storage Integration (run as ACCOUNTADMIN once per environment)
CREATE STORAGE INTEGRATION IF NOT EXISTS S3_FINANCIAL_INTEGRATION
    TYPE                      = EXTERNAL_STAGE
    STORAGE_PROVIDER          = 'S3'
    ENABLED                   = TRUE
    STORAGE_AWS_ROLE_ARN      = 'arn:aws:iam::<AWS_ACCOUNT_ID>:role/snowflake-financial-dw-role'
    STORAGE_ALLOWED_LOCATIONS = ('s3://your-financial-data-lake/raw/')
    COMMENT = 'S3 integration for financial data lake ingestion';

-- Retrieve trust policy values to configure IAM:
DESC INTEGRATION S3_FINANCIAL_INTEGRATION;
-- Copy STORAGE_AWS_IAM_USER_ARN and STORAGE_AWS_EXTERNAL_ID into the IAM role trust policy.

-- Grant ROLE_DEPLOYER usage on the integration:
GRANT USAGE ON INTEGRATION S3_FINANCIAL_INTEGRATION TO ROLE ROLE_DEPLOYER;

-- Step 2: External stage
CREATE STAGE IF NOT EXISTS S3_RAW_STAGE
    URL               = 's3://your-financial-data-lake/raw/'
    STORAGE_INTEGRATION = S3_FINANCIAL_INTEGRATION
    DIRECTORY         = (ENABLE = TRUE AUTO_REFRESH = TRUE)
    COMMENT           = 'S3 external stage — production ingestion';

-- Step 3: Per-client, per-entity sub-stages (optional — improves COPY clarity)
CREATE STAGE IF NOT EXISTS S3_CLIENT_A_CSV
    URL               = 's3://your-financial-data-lake/raw/client_a/csv/'
    STORAGE_INTEGRATION = S3_FINANCIAL_INTEGRATION
    FILE_FORMAT       = (FORMAT_NAME = CSV_FORMAT)
    COMMENT           = 'Client A CSV files (customers, orders, products)';

CREATE STAGE IF NOT EXISTS S3_CLIENT_A_XML
    URL               = 's3://your-financial-data-lake/raw/client_a/xml/'
    STORAGE_INTEGRATION = S3_FINANCIAL_INTEGRATION
    FILE_FORMAT       = (FORMAT_NAME = XML_FORMAT)
    COMMENT           = 'Client A XML transaction files';

CREATE STAGE IF NOT EXISTS S3_CLIENT_B_CSV
    URL               = 's3://your-financial-data-lake/raw/client_b/csv/'
    STORAGE_INTEGRATION = S3_FINANCIAL_INTEGRATION
    FILE_FORMAT       = (FORMAT_NAME = CSV_FORMAT)
    COMMENT           = 'Client B CSV files (customers, orders, products, payments)';

CREATE STAGE IF NOT EXISTS S3_CLIENT_B_JSON
    URL               = 's3://your-financial-data-lake/raw/client_b/json/'
    STORAGE_INTEGRATION = S3_FINANCIAL_INTEGRATION
    FILE_FORMAT       = (FORMAT_NAME = JSON_FORMAT)
    COMMENT           = 'Client B JSON transaction files';
*/
