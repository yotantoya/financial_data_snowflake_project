-- =============================================================================
-- 06_dataops / 03_row_access_policies.sql
-- Purpose : Row-level security — each client can only see their own data.
--           Implemented as Snowflake Row Access Policies on fact and dim tables.
-- =============================================================================

USE ROLE ACCOUNTADMIN;
USE DATABASE FINANCIAL_DW_DEV;
USE SCHEMA PRESENTATION;

-- ---------------------------------------------------------------------------
-- Row Access Policy: restrict fact/dim rows by client_id
-- Admins and the pipeline roles see all clients.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE ROW ACCESS POLICY CLIENT_ISOLATION_POLICY
AS (client_id VARCHAR) RETURNS BOOLEAN ->
    -- Admin and pipeline roles see all rows
    CURRENT_ROLE() IN ('ROLE_ADMIN', 'ROLE_DEPLOYER',
                        'ROLE_STAGING_TRANSFORMER', 'ROLE_PRESENTATION_LOADER')
    -- Client-scoped roles see only their client (session variable set at login)
    OR client_id = CURRENT_CLIENT_CONTEXT()
    -- UNKNOWN rows visible to all
    OR client_id = 'UNKNOWN'
COMMENT = 'Row-level security: each client sees only their own data unless admin role';

-- NOTE: CURRENT_CLIENT_CONTEXT() is a placeholder.
-- In practice, use: GET_PATH(PARSE_JSON(CURRENT_AVAILABLE_ROLES()), 'client_id')::STRING
-- or set a session variable at login:
--   SET CLIENT_SCOPE = 'CLIENT_A';
-- and reference GETVARIABLE('CLIENT_SCOPE') in the policy.

-- Apply to dimension and fact tables that carry client_id
ALTER TABLE PRESENTATION.FCT_TRANSACTIONS    ADD ROW ACCESS POLICY CLIENT_ISOLATION_POLICY ON (client_sk::VARCHAR);
ALTER TABLE PRESENTATION.FCT_ORDER_ITEMS     ADD ROW ACCESS POLICY CLIENT_ISOLATION_POLICY ON (client_sk::VARCHAR);
ALTER TABLE PRESENTATION.DIM_CUSTOMER        ADD ROW ACCESS POLICY CLIENT_ISOLATION_POLICY ON (client_id);
ALTER TABLE PRESENTATION.DIM_PRODUCT         ADD ROW ACCESS POLICY CLIENT_ISOLATION_POLICY ON (client_id);

-- ---------------------------------------------------------------------------
-- Remove policy (for maintenance or testing):
-- ALTER TABLE PRESENTATION.FCT_TRANSACTIONS REMOVE ROW ACCESS POLICY CLIENT_ISOLATION_POLICY;
-- ---------------------------------------------------------------------------
