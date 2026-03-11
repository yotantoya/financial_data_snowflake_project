-- =============================================================================
-- 04_canonical_ddl / 03_dim_client.sql
-- 04_canonical_ddl / 04_dim_payment_method.sql
-- 04_canonical_ddl / 05_dim_channel.sql
-- (All small static SCD-1 dimensions combined in one file for brevity)
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;
USE SCHEMA   PRESENTATION;
USE WAREHOUSE TRANSFORM_WH;

-- ===========================================================================
-- DIM_CLIENT — SCD Type 1
-- ===========================================================================
CREATE TABLE IF NOT EXISTS DIM_CLIENT (
    client_sk       INT          NOT NULL DEFAULT SEQ_CLIENT_SK.NEXTVAL,
    client_id       VARCHAR      NOT NULL UNIQUE,
    client_name     VARCHAR,
    data_format     VARCHAR      COMMENT 'CSV+XML, CSV+JSON',
    region          VARCHAR,
    onboarded_date  DATE,
    CONSTRAINT pk_dim_client PRIMARY KEY (client_sk)
)
DATA_RETENTION_TIME_IN_DAYS = 7
COMMENT = 'Source client registry. One row per client. SCD-1.';

-- Seed rows
INSERT INTO DIM_CLIENT (client_id, client_name, data_format, region, onboarded_date)
SELECT * FROM (VALUES
    (-1::INT, 'UNKNOWN', 'Unknown Client',  'Unknown', 'Unknown', NULL::DATE),
    ( 1::INT, 'CLIENT_A', 'Client A',       'CSV+XML',  'US',     '2025-01-01'),
    ( 2::INT, 'CLIENT_B', 'Client B',       'CSV+JSON', 'US',     '2025-06-01')
) v(sk, dummy, client_id, client_name, data_format, region, onboarded_date)
WHERE NOT EXISTS (SELECT 1 FROM DIM_CLIENT WHERE client_id = v.client_id);
-- Note: surrogate key is handled by the sequence; the seed above uses explicit values
-- for the static rows. In practice, use explicit INSERT with known SKs for small static dims.

-- ===========================================================================
-- DIM_PAYMENT_METHOD — SCD Type 1
-- ===========================================================================
CREATE TABLE IF NOT EXISTS DIM_PAYMENT_METHOD (
    payment_method_sk   INT     NOT NULL DEFAULT SEQ_PAYMENT_METHOD_SK.NEXTVAL,
    method_code         VARCHAR NOT NULL UNIQUE,
    method_name         VARCHAR,
    method_group        VARCHAR COMMENT 'Card, Wallet, Bank, Other',
    CONSTRAINT pk_dim_payment_method PRIMARY KEY (payment_method_sk)
)
DATA_RETENTION_TIME_IN_DAYS = 7
COMMENT = 'Payment method dimension. Seeded at deploy time. SCD-1.';

INSERT INTO DIM_PAYMENT_METHOD (method_code, method_name, method_group)
SELECT * FROM (VALUES
    ('UNKNOWN',     'Unknown',       'Other'),
    ('CREDITCARD',  'Credit Card',   'Card'),
    ('DEBITCARD',   'Debit Card',    'Card'),
    ('PAYPAL',      'PayPal',        'Wallet'),
    ('BANKTRANSFER','Bank Transfer', 'Bank'),
    ('APPLEPAY',    'Apple Pay',     'Wallet'),
    ('GOOGLEPAY',   'Google Pay',    'Wallet')
) v(method_code, method_name, method_group)
WHERE NOT EXISTS (
    SELECT 1 FROM DIM_PAYMENT_METHOD
    WHERE method_code = UPPER(v.method_code)
);

-- ===========================================================================
-- DIM_CHANNEL — SCD Type 1
-- ===========================================================================
CREATE TABLE IF NOT EXISTS DIM_CHANNEL (
    channel_sk      INT     NOT NULL DEFAULT SEQ_CHANNEL_SK.NEXTVAL,
    channel_code    VARCHAR NOT NULL UNIQUE,
    channel_name    VARCHAR,
    channel_type    VARCHAR COMMENT 'Online, Offline, API',
    CONSTRAINT pk_dim_channel PRIMARY KEY (channel_sk)
)
DATA_RETENTION_TIME_IN_DAYS = 7
COMMENT = 'Sales channel dimension. Seeded at deploy time. SCD-1.';

INSERT INTO DIM_CHANNEL (channel_code, channel_name, channel_type)
SELECT * FROM (VALUES
    ('UNKNOWN',    'Unknown',      'Unknown'),
    ('WEB',        'Web',          'Online'),
    ('MOBILE',     'Mobile App',   'Online'),
    ('MOBILEAPP',  'Mobile App',   'Online'),
    ('POS',        'Point of Sale','Offline'),
    ('API',        'API',          'API'),
    ('REFERRAL',   'Referral',     'Online')
) v(channel_code, channel_name, channel_type)
WHERE NOT EXISTS (
    SELECT 1 FROM DIM_CHANNEL WHERE channel_code = UPPER(v.channel_code)
);
