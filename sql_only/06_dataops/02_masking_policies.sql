-- =============================================================================
-- 06_dataops / 02_masking_policies.sql
-- Purpose : Dynamic data masking for PII and sensitive financial fields.
--           AWS Well-Architected: Security pillar.
-- Run as  : ACCOUNTADMIN (masking policy creation requires elevated privileges)
-- =============================================================================

USE ROLE ACCOUNTADMIN;
USE DATABASE FINANCIAL_DW_DEV;
USE SCHEMA PRESENTATION;

-- ---------------------------------------------------------------------------
-- Email masking: show first 2 chars + domain stub for non-PII roles
-- ---------------------------------------------------------------------------
CREATE OR REPLACE MASKING POLICY MASK_EMAIL
AS (val STRING) RETURNS STRING ->
    CASE
        WHEN CURRENT_ROLE() IN ('ROLE_ANALYST_PII', 'ROLE_ADMIN', 'ROLE_DEPLOYER') THEN val
        WHEN val IS NULL THEN NULL
        ELSE REGEXP_REPLACE(val, '^(.{2})([^@]*)(@.*)', '\\1****\\3')
    END
COMMENT = 'Masks email local-part beyond first 2 characters for non-PII roles';

-- ---------------------------------------------------------------------------
-- Full name masking: show initials only for non-PII roles
-- ---------------------------------------------------------------------------
CREATE OR REPLACE MASKING POLICY MASK_FULL_NAME
AS (val STRING) RETURNS STRING ->
    CASE
        WHEN CURRENT_ROLE() IN ('ROLE_ANALYST_PII', 'ROLE_ADMIN', 'ROLE_DEPLOYER') THEN val
        WHEN val IS NULL THEN NULL
        ELSE REGEXP_REPLACE(val, '([A-Za-z])[A-Za-z]+', '\\1.')
    END
COMMENT = 'Masks full name to initials for non-PII roles';

-- ---------------------------------------------------------------------------
-- Payment amount masking: hide exact amounts from non-finance roles
-- ---------------------------------------------------------------------------
CREATE OR REPLACE MASKING POLICY MASK_PAYMENT_AMOUNT
AS (val NUMBER) RETURNS NUMBER ->
    CASE
        WHEN CURRENT_ROLE() IN ('ROLE_FINANCE_ANALYST', 'ROLE_ADMIN', 'ROLE_DEPLOYER') THEN val
        ELSE NULL  -- Return NULL rather than a fake number; prevents silent errors
    END
COMMENT = 'Masks payment amounts for non-finance roles';

-- ---------------------------------------------------------------------------
-- Apply masking policies to DIM_CUSTOMER
-- ---------------------------------------------------------------------------
ALTER TABLE PRESENTATION.DIM_CUSTOMER
    MODIFY COLUMN email     SET MASKING POLICY MASK_EMAIL;

ALTER TABLE PRESENTATION.DIM_CUSTOMER
    MODIFY COLUMN full_name SET MASKING POLICY MASK_FULL_NAME;

ALTER TABLE PRESENTATION.DIM_CUSTOMER
    MODIFY COLUMN first_name SET MASKING POLICY MASK_FULL_NAME;

ALTER TABLE PRESENTATION.DIM_CUSTOMER
    MODIFY COLUMN last_name SET MASKING POLICY MASK_FULL_NAME;

-- Apply to FCT_TRANSACTIONS (payment amounts)
ALTER TABLE PRESENTATION.FCT_TRANSACTIONS
    MODIFY COLUMN payment_amount SET MASKING POLICY MASK_PAYMENT_AMOUNT;
