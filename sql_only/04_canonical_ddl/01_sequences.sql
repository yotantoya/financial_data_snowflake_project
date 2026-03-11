-- =============================================================================
-- 04_canonical_ddl / 01_sequences.sql
-- Purpose : Snowflake sequences for all surrogate keys.
--           Using sequences (vs AUTOINCREMENT) allows use inside MERGE statements.
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;
USE SCHEMA   PRESENTATION;
USE WAREHOUSE TRANSFORM_WH;

CREATE SEQUENCE IF NOT EXISTS SEQ_CUSTOMER_SK    START = 1  INCREMENT = 1;
CREATE SEQUENCE IF NOT EXISTS SEQ_PRODUCT_SK     START = 1  INCREMENT = 1;
CREATE SEQUENCE IF NOT EXISTS SEQ_TRANSACTION_SK START = 1  INCREMENT = 1;
CREATE SEQUENCE IF NOT EXISTS SEQ_ORDER_ITEM_SK  START = 1  INCREMENT = 1;
-- Static dims use small integer seeds (payment_method, channel, client):
CREATE SEQUENCE IF NOT EXISTS SEQ_PAYMENT_METHOD_SK START = 1  INCREMENT = 1;
CREATE SEQUENCE IF NOT EXISTS SEQ_CHANNEL_SK         START = 1  INCREMENT = 1;
CREATE SEQUENCE IF NOT EXISTS SEQ_CLIENT_SK          START = 1  INCREMENT = 1;
