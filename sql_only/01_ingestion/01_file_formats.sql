-- =============================================================================
-- 01_ingestion / 01_file_formats.sql
-- Purpose : Named file format objects for every source type.
--           Named formats are reused across COPY INTO and Snowpipe definitions.
-- Run as  : ROLE_LANDING_LOADER (or ROLE_DEPLOYER)
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;
USE SCHEMA   LANDING;
USE ROLE     ROLE_DEPLOYER;

-- ---------------------------------------------------------------------------
-- CSV — general purpose (Client A and Client B/C)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FILE FORMAT CSV_FORMAT
    TYPE                         = CSV
    SKIP_HEADER                  = 1          -- first row is column headers
    FIELD_OPTIONALLY_ENCLOSED_BY = '"'        -- handles quoted strings with commas
    NULL_IF                      = ('', 'NULL', 'null', 'N/A', '--')
    TRIM_SPACE                   = TRUE       -- strip leading/trailing whitespace
    DATE_FORMAT                  = 'AUTO'     -- let Snowflake infer ISO dates
    TIMESTAMP_FORMAT             = 'AUTO'
    EMPTY_FIELD_AS_NULL          = TRUE       -- empty column = NULL (not empty string)
    ERROR_ON_COLUMN_COUNT_MISMATCH = FALSE    -- tolerate extra/missing columns
    COMMENT = 'Standard CSV format for all client CSV sources';

-- ---------------------------------------------------------------------------
-- XML — Snowflake stores XML as VARIANT; no columnar format exists.
--       The "XML" file format is used only to hint the parser.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FILE FORMAT XML_FORMAT
    TYPE                  = XML
    STRIP_OUTER_ELEMENT   = TRUE   -- removes the root element wrapper so each
                                   -- <Transaction> becomes a top-level VARIANT row
                                   -- NOTE: set FALSE if file has multiple root nodes
    COMMENT = 'XML format — loads each top-level element as a VARIANT row';

-- ---------------------------------------------------------------------------
-- JSON — the source file is a single JSON object (not array-of-objects)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FILE FORMAT JSON_FORMAT
    TYPE             = JSON
    STRIP_OUTER_ARRAY = FALSE   -- root is {}, not []; we FLATTEN the nested array
    NULL_IF          = ('null', 'NULL', '')
    STRIP_NULL_VALUES = FALSE   -- preserve null values for DQ detection
    COMMENT = 'JSON format — whole file is one JSON object; transactions key is array';
