-- =============================================================================
-- 03_data_quality / 03_sp_load_staging.sql
-- Purpose : Stored procedures that implement all business rule decisions (BRDs)
--           from EDA findings. Each procedure:
--             1. Applies DQ rules (dedup, null handling, type casting, validation)
--             2. Routes bad rows to QUARANTINE tables
--             3. Logs violations in DQ_VIOLATION_LOG
--             4. Inserts clean rows into STG_* tables
--
-- Execution: Called by Snowflake Tasks (see 06_dataops/04_tasks.sql)
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;
USE SCHEMA   STAGING;
USE WAREHOUSE TRANSFORM_WH;

-- ===========================================================================
-- SP: LOAD_STG_CUSTOMERS
-- Sources: LANDING.CLIENT_A_CUSTOMERS + LANDING.CLIENT_C_CUSTOMERS
-- Rules:   BRD-01, BRD-03, BRD-04, BRD-05, BRD-15
-- ===========================================================================
CREATE OR REPLACE PROCEDURE SP_LOAD_STG_CUSTOMERS(batch_id VARCHAR)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS CALLER
AS
$$
BEGIN
    -- -----------------------------------------------------------------------
    -- STEP 1: Quarantine ghost rows (BRD-15)
    -- Ghost = customer_id is null/empty AND email is null/empty
    -- -----------------------------------------------------------------------
    INSERT INTO STAGING.QUARANTINE_CUSTOMERS (
        quarantine_reason, rule_id,
        customer_id, first_name, last_name, email,
        loyalty_tier, signup_source, is_active,
        _client_id, _source_file, _file_row_number
    )
    SELECT
        'Ghost row: customer_id and email are both null/empty', 'BRD-15',
        customer_id, first_name, last_name, email,
        loyalty_tier, signup_source, is_active,
        'CLIENT_A', _source_file, _file_row_number
    FROM LANDING.CLIENT_A_CUSTOMERS
    WHERE NULLIF(TRIM(COALESCE(customer_id,'')),   '') IS NULL
      AND NULLIF(TRIM(COALESCE(email,'')),          '') IS NULL
      AND NULLIF(TRIM(COALESCE(first_name,'')),     '') IS NULL;

    INSERT INTO STAGING.QUARANTINE_CUSTOMERS (
        quarantine_reason, rule_id,
        customer_id, customer_name, email, segment, is_active,
        _client_id, _source_file, _file_row_number
    )
    SELECT
        'Ghost row: customer_id and name/email are all null/empty', 'BRD-15',
        customer_id, customer_name, email, segment, is_active,
        'CLIENT_B', _source_file, _file_row_number
    FROM LANDING.CLIENT_C_CUSTOMERS
    WHERE NULLIF(TRIM(COALESCE(customer_id,'')),     '') IS NULL
      AND NULLIF(TRIM(COALESCE(customer_name,'')),   '') IS NULL
      AND NULLIF(TRIM(COALESCE(email,'')),            '') IS NULL;

    -- -----------------------------------------------------------------------
    -- STEP 2: Load clean + flagged rows into STG_CUSTOMERS
    --         Dedup using ROW_NUMBER (BRD-01): keep first occurrence per
    --         (customer_id, client_id) ordered by _file_row_number.
    -- -----------------------------------------------------------------------
    INSERT INTO STAGING.STG_CUSTOMERS (
        customer_id, client_id,
        first_name, last_name, full_name, email, email_valid,
        loyalty_tier, segment, signup_source, is_active,
        dq_flag, dq_notes,
        _source_table, _source_file, _file_row_number, _batch_id
    )
    WITH client_a_deduped AS (
        SELECT *,
               ROW_NUMBER() OVER (
                   PARTITION BY customer_id
                   ORDER BY _file_row_number ASC
               ) AS rn
        FROM LANDING.CLIENT_A_CUSTOMERS
        WHERE NULLIF(TRIM(COALESCE(customer_id,'')), '') IS NOT NULL  -- exclude ghost rows
    ),
    client_a_clean AS (
        SELECT
            TRIM(customer_id)                                    AS customer_id,
            'CLIENT_A'                                           AS client_id,
            NULLIF(TRIM(COALESCE(first_name, '')), '')           AS first_name,
            NULLIF(TRIM(COALESCE(last_name, '')),  '')           AS last_name,
            TRIM(COALESCE(NULLIF(TRIM(first_name),''), '') || ' ' ||
                 COALESCE(NULLIF(TRIM(last_name),''),  ''))      AS full_name,
            -- Email: NULL if invalid or empty (BRD-04, BRD-05)
            CASE
                WHEN NULLIF(TRIM(COALESCE(email,'')), '') IS NULL THEN NULL
                WHEN NOT REGEXP_LIKE(email, '^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$')
                    THEN NULL
                ELSE TRIM(LOWER(email))
            END                                                  AS email,
            CASE
                WHEN NULLIF(TRIM(COALESCE(email,'')), '') IS NULL THEN FALSE
                WHEN REGEXP_LIKE(email, '^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$')
                    THEN TRUE
                ELSE FALSE
            END                                                  AS email_valid,
            NULLIF(TRIM(UPPER(COALESCE(loyalty_tier,''))), '')   AS loyalty_tier,
            NULL::VARCHAR                                         AS segment,
            NULLIF(TRIM(COALESCE(signup_source,'')), '')         AS signup_source,
            IFF(UPPER(TRIM(COALESCE(is_active,'true'))) = 'TRUE', TRUE, FALSE) AS is_active,
            -- DQ flag conditions
            (   NULLIF(TRIM(COALESCE(first_name,'')),'') IS NULL
             OR NULLIF(TRIM(COALESCE(loyalty_tier,'')),'') IS NULL
             OR NULLIF(TRIM(COALESCE(email,'')),          '') IS NULL
             OR (NULLIF(TRIM(COALESCE(email,'')), '') IS NOT NULL
                 AND NOT REGEXP_LIKE(email, '^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$'))
            )                                                     AS dq_flag,
            ARRAY_TO_STRING(ARRAY_CONSTRUCT(
                IFF(NULLIF(TRIM(COALESCE(first_name,'')),'') IS NULL, 'missing_first_name', NULL),
                IFF(NULLIF(TRIM(COALESCE(loyalty_tier,'')),'') IS NULL, 'missing_loyalty_tier', NULL),
                IFF(NULLIF(TRIM(COALESCE(email,'')),          '') IS NULL, 'missing_email', NULL),
                IFF(NULLIF(TRIM(COALESCE(email,'')),          '') IS NOT NULL
                    AND NOT REGEXP_LIKE(email, '^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$'),
                    'invalid_email', NULL)
            ), '|')                                               AS dq_notes,
            'LANDING.CLIENT_A_CUSTOMERS'                          AS _source_table,
            _source_file, _file_row_number,
            rn
        FROM client_a_deduped
    ),
    -- Log duplicates to DQ_VIOLATION_LOG before discarding them
    client_a_dups AS (
        SELECT
            'LANDING.CLIENT_A_CUSTOMERS' AS source_table,
            _source_file, _file_row_number,
            'CUSTOMER'                    AS entity_type,
            TRIM(customer_id)             AS natural_key,
            'CLIENT_A'                    AS client_id_val,
            'BRD-01'                      AS rule_id,
            'Duplicate customer_id — keeping first occurrence' AS rule_description,
            'customer_id'                 AS field_name,
            TRIM(customer_id)             AS field_value,
            'QUARANTINED'                 AS action_taken
        FROM client_a_deduped
        WHERE rn > 1
    ),
    client_b_deduped AS (
        SELECT *,
               ROW_NUMBER() OVER (
                   PARTITION BY customer_id
                   ORDER BY _file_row_number ASC
               ) AS rn
        FROM LANDING.CLIENT_C_CUSTOMERS
        WHERE NULLIF(TRIM(COALESCE(customer_id,'')), '') IS NOT NULL
    ),
    client_b_clean AS (
        SELECT
            TRIM(customer_id)                                    AS customer_id,
            'CLIENT_B'                                           AS client_id,
            SPLIT_PART(TRIM(COALESCE(customer_name,'')), ' ', 1) AS first_name,
            IFF(CHARINDEX(' ', TRIM(COALESCE(customer_name,''))) > 0,
                SUBSTR(TRIM(customer_name), CHARINDEX(' ', TRIM(customer_name)) + 1),
                NULL)                                            AS last_name,
            NULLIF(TRIM(COALESCE(customer_name, '')), '')        AS full_name,
            CASE
                WHEN NULLIF(TRIM(COALESCE(email,'')), '') IS NULL THEN NULL
                WHEN NOT REGEXP_LIKE(email, '^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$')
                    THEN NULL
                ELSE TRIM(LOWER(email))
            END                                                  AS email,
            CASE
                WHEN NULLIF(TRIM(COALESCE(email,'')), '') IS NULL THEN FALSE
                WHEN REGEXP_LIKE(email, '^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$')
                    THEN TRUE
                ELSE FALSE
            END                                                  AS email_valid,
            NULL::VARCHAR                                         AS loyalty_tier,
            NULLIF(TRIM(UPPER(COALESCE(segment,''))), '')        AS segment,
            NULL::VARCHAR                                         AS signup_source,
            IFF(UPPER(TRIM(COALESCE(is_active,'true'))) = 'TRUE', TRUE, FALSE) AS is_active,
            (   NULLIF(TRIM(COALESCE(customer_name,'')),'') IS NULL
             OR NULLIF(TRIM(COALESCE(email,'')),        '') IS NULL
            )                                                     AS dq_flag,
            ARRAY_TO_STRING(ARRAY_CONSTRUCT(
                IFF(NULLIF(TRIM(COALESCE(customer_name,'')),'') IS NULL, 'missing_name', NULL),
                IFF(NULLIF(TRIM(COALESCE(email,'')), '') IS NULL, 'missing_email', NULL),
                IFF(NULLIF(TRIM(COALESCE(email,'')), '') IS NOT NULL
                    AND NOT REGEXP_LIKE(email, '^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$'),
                    'invalid_email', NULL)
            ), '|')                                               AS dq_notes,
            'LANDING.CLIENT_C_CUSTOMERS'                          AS _source_table,
            _source_file, _file_row_number,
            rn
        FROM client_b_deduped
    )
    SELECT
        customer_id, client_id,
        first_name, last_name, full_name, email, email_valid,
        loyalty_tier, segment, signup_source, is_active,
        dq_flag, dq_notes,
        _source_table, _source_file, _file_row_number, :batch_id
    FROM client_a_clean WHERE rn = 1
    UNION ALL
    SELECT
        customer_id, client_id,
        first_name, last_name, full_name, email, email_valid,
        loyalty_tier, segment, signup_source, is_active,
        dq_flag, dq_notes,
        _source_table, _source_file, _file_row_number, :batch_id
    FROM client_b_clean WHERE rn = 1;

    -- -----------------------------------------------------------------------
    -- STEP 3: Log all duplicate violations
    -- -----------------------------------------------------------------------
    INSERT INTO STAGING.DQ_VIOLATION_LOG (
        source_table, source_file, source_row_number, entity_type,
        natural_key, client_id, rule_id, rule_description,
        field_name, field_value, action_taken
    )
    SELECT
        'LANDING.CLIENT_A_CUSTOMERS', _source_file, _file_row_number,
        'CUSTOMER', customer_id, 'CLIENT_A', 'BRD-01',
        'Duplicate customer_id — extra copy discarded',
        'customer_id', customer_id, 'QUARANTINED'
    FROM LANDING.CLIENT_A_CUSTOMERS
    WHERE customer_id IN (
        SELECT customer_id FROM LANDING.CLIENT_A_CUSTOMERS
        GROUP BY customer_id HAVING COUNT(*) > 1
    )
    QUALIFY ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY _file_row_number) > 1;

    RETURN 'SP_LOAD_STG_CUSTOMERS completed for batch: ' || :batch_id;
END;
$$;

-- ===========================================================================
-- SP: LOAD_STG_PRODUCTS
-- Sources: LANDING.CLIENT_A_PRODUCTS + LANDING.CLIENT_C_PRODUCTS
-- Rules:   BRD-01, BRD-11 (zero-price anomalous products → quarantine)
-- ===========================================================================
CREATE OR REPLACE PROCEDURE SP_LOAD_STG_PRODUCTS(batch_id VARCHAR)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS CALLER
AS
$$
BEGIN
    -- Quarantine anomalous products (BRD-11: zero price + unknown)
    INSERT INTO STAGING.QUARANTINE_PRODUCTS (
        quarantine_reason, rule_id,
        sku, product_name, category, unit_price, currency, is_active,
        _client_id, _source_file, _file_row_number
    )
    SELECT
        'Zero price + unknown/inactive product', 'BRD-11',
        sku, product_name, category, unit_price, currency, is_active,
        'CLIENT_A', _source_file, _file_row_number
    FROM LANDING.CLIENT_A_PRODUCTS
    WHERE TRY_TO_DECIMAL(unit_price, 10, 2) = 0
      AND (UPPER(TRIM(COALESCE(product_name,''))) = 'UNKNOWN PRODUCT'
           OR UPPER(TRIM(COALESCE(is_active,''))  ) = 'FALSE')
    UNION ALL
    SELECT
        'Zero price + unknown/inactive product', 'BRD-11',
        sku, product_name, category, unit_price, currency, is_active,
        'CLIENT_B', _source_file, _file_row_number
    FROM LANDING.CLIENT_C_PRODUCTS
    WHERE TRY_TO_DECIMAL(unit_price, 10, 2) = 0
      AND (UPPER(TRIM(COALESCE(product_name,''))) = 'UNKNOWN PRODUCT'
           OR UPPER(TRIM(COALESCE(is_active,''))) = 'FALSE');

    -- Load clean products (dedup + type cast)
    INSERT INTO STAGING.STG_PRODUCTS (
        sku, client_id, product_name, category, unit_price, currency,
        is_active, dq_flag, dq_notes,
        _source_table, _source_file, _file_row_number, _batch_id
    )
    WITH combined AS (
        SELECT sku, 'CLIENT_A' AS client_id, product_name, category,
               unit_price, currency, is_active, _source_file, _file_row_number,
               'LANDING.CLIENT_A_PRODUCTS' AS src_tbl
        FROM LANDING.CLIENT_A_PRODUCTS
        UNION ALL
        SELECT sku, 'CLIENT_B', product_name, category,
               unit_price, currency, is_active, _source_file, _file_row_number,
               'LANDING.CLIENT_C_PRODUCTS'
        FROM LANDING.CLIENT_C_PRODUCTS
    ),
    ranked AS (
        SELECT *,
               ROW_NUMBER() OVER (
                   PARTITION BY sku, client_id
                   ORDER BY _file_row_number ASC
               ) AS rn
        FROM combined
        -- Exclude ghost rows already quarantined
        WHERE NULLIF(TRIM(COALESCE(sku,'')), '') IS NOT NULL
          AND NOT (TRY_TO_DECIMAL(unit_price,10,2) = 0
                   AND UPPER(TRIM(COALESCE(product_name,''))) = 'UNKNOWN PRODUCT'
                   AND UPPER(TRIM(COALESCE(is_active,''))) = 'FALSE')
    )
    SELECT
        TRIM(sku), client_id,
        NULLIF(TRIM(COALESCE(product_name,'')), ''),
        NULLIF(TRIM(COALESCE(category,'')), ''),
        TRY_TO_DECIMAL(unit_price, 10, 2),
        TRIM(UPPER(COALESCE(currency,'USD'))),
        IFF(UPPER(TRIM(COALESCE(is_active,'true'))) = 'TRUE', TRUE, FALSE),
        TRY_TO_DECIMAL(unit_price, 10, 2) < 0,
        IFF(TRY_TO_DECIMAL(unit_price, 10, 2) < 0, 'negative_price', NULL),
        src_tbl, _source_file, _file_row_number, :batch_id
    FROM ranked
    WHERE rn = 1;

    RETURN 'SP_LOAD_STG_PRODUCTS completed for batch: ' || :batch_id;
END;
$$;

-- ===========================================================================
-- SP: LOAD_STG_TRANSACTIONS
-- Sources: LANDING.CLIENT_A_TRANSACTIONS_XML + CLIENT_C_TRANSACTIONS_JSON
-- Rules:   BRD-01..07, BRD-09, BRD-10
-- ===========================================================================
CREATE OR REPLACE PROCEDURE SP_LOAD_STG_TRANSACTIONS(batch_id VARCHAR)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS CALLER
AS
$$
BEGIN
    -- -----------------------------------------------------------------------
    -- XML transactions from Client A
    -- -----------------------------------------------------------------------
    INSERT INTO STAGING.STG_TRANSACTIONS (
        transaction_id, order_id, client_id, order_date, customer_id,
        payment_method, payment_amount, payment_currency, is_refund,
        order_status, channel, source_format,
        dq_flag, dq_notes, _source_file, _batch_id
    )
    WITH xml_flat AS (
        SELECT
            NULLIF(TRIM(XMLGET(t.value, 'TransactionID'):"$"::STRING),  '') AS transaction_id,
            NULLIF(TRIM(XMLGET(t.value:"Order", 'OrderID'):"$"::STRING), '') AS order_id,
            NULLIF(TRIM(XMLGET(t.value:"Order", 'OrderDate'):"$"::STRING),'') AS order_date_raw,
            NULLIF(TRIM(XMLGET(t.value:"Order"."Customer",'CustomerID'):"$"::STRING),'') AS customer_id,
            XMLGET(t.value:"Payment", 'Method'):"$"::STRING               AS payment_method,
            TRY_TO_DECIMAL(XMLGET(t.value:"Payment",'Amount'):"$"::STRING, 14, 2) AS payment_amount,
            x._source_file
        FROM LANDING.CLIENT_A_TRANSACTIONS_XML x,
             LATERAL FLATTEN(input => x.raw_xml:"SalesData"."Transaction") t
    ),
    xml_deduped AS (
        SELECT *,
               ROW_NUMBER() OVER (
                   PARTITION BY transaction_id
                   ORDER BY _source_file ASC
               ) AS rn
        FROM xml_flat
        WHERE transaction_id IS NOT NULL  -- BRD-02: quarantine empty TxnID rows separately
    )
    SELECT
        transaction_id, order_id, 'CLIENT_A', TRY_TO_DATE(order_date_raw),
        customer_id, payment_method,
        payment_amount, 'USD',
        payment_amount < 0                AS is_refund,
        NULL::VARCHAR,                    -- order_status not in XML
        NULL::VARCHAR,                    -- channel not in XML
        'XML',
        (order_id IS NULL OR customer_id IS NULL OR payment_amount IS NULL
         OR TRY_TO_DATE(order_date_raw) IS NULL) AS dq_flag,
        ARRAY_TO_STRING(ARRAY_CONSTRUCT(
            IFF(order_id IS NULL,  'missing_order_id', NULL),
            IFF(customer_id IS NULL, 'missing_customer_id', NULL),
            IFF(payment_amount IS NULL, 'missing_payment_amount', NULL),
            IFF(TRY_TO_DATE(order_date_raw) IS NULL AND order_date_raw IS NOT NULL,
                'invalid_order_date', NULL),
            IFF(TRY_TO_DATE(order_date_raw) IS NULL AND order_date_raw IS NULL,
                'missing_order_date', NULL)
        ), '|'),
        _source_file, :batch_id
    FROM xml_deduped WHERE rn = 1;

    -- Quarantine XML records with empty TransactionID (BRD-02)
    INSERT INTO STAGING.QUARANTINE_TRANSACTIONS (
        quarantine_reason, rule_id, transaction_id, order_id, customer_id,
        payment_method, payment_amount, source_format, _client_id, _source_file
    )
    SELECT
        'Empty TransactionID — unidentifiable record', 'BRD-02',
        NULL, XMLGET(t.value:"Order",'OrderID'):"$"::STRING,
        XMLGET(t.value:"Order"."Customer",'CustomerID'):"$"::STRING,
        XMLGET(t.value:"Payment",'Method'):"$"::STRING,
        XMLGET(t.value:"Payment",'Amount'):"$"::STRING,
        'XML', 'CLIENT_A', x._source_file
    FROM LANDING.CLIENT_A_TRANSACTIONS_XML x,
         LATERAL FLATTEN(input => x.raw_xml:"SalesData"."Transaction") t
    WHERE NULLIF(TRIM(XMLGET(t.value,'TransactionID'):"$"::STRING), '') IS NULL;

    -- -----------------------------------------------------------------------
    -- JSON transactions from Client B/C
    -- -----------------------------------------------------------------------
    INSERT INTO STAGING.STG_TRANSACTIONS (
        transaction_id, order_id, client_id, order_date, customer_id,
        payment_method, payment_amount, payment_currency, is_refund,
        order_status, channel, source_format,
        dq_flag, dq_notes, _source_file, _batch_id
    )
    WITH json_flat AS (
        SELECT
            NULLIF(TRIM(t.value:id::STRING), '')                   AS transaction_id,
            NULLIF(TRIM(t.value:order:id::STRING), '')             AS order_id,
            NULLIF(t.value:order:date::STRING, '')                 AS order_date_raw,
            NULLIF(TRIM(t.value:order:customer:id::STRING), '')    AS customer_id,
            t.value:payment:method::STRING                         AS payment_method,
            t.value:payment:total::DECIMAL(14,2)                   AS payment_amount,
            x._source_file
        FROM LANDING.CLIENT_C_TRANSACTIONS_JSON x,
             LATERAL FLATTEN(input => x.raw_json:transactions) t
    ),
    json_deduped AS (
        SELECT *,
               ROW_NUMBER() OVER (
                   PARTITION BY transaction_id
                   ORDER BY _source_file ASC
               ) AS rn
        FROM json_flat
        WHERE transaction_id IS NOT NULL
    )
    SELECT
        transaction_id, order_id, 'CLIENT_B', TRY_TO_DATE(order_date_raw),
        customer_id, payment_method,
        payment_amount, 'USD', FALSE,   -- JSON has no refund indicator; classify via Payments CSV
        NULL::VARCHAR, NULL::VARCHAR, 'JSON',
        (order_id IS NULL OR customer_id IS NULL OR payment_amount IS NULL
         OR (order_date_raw IS NOT NULL AND TRY_TO_DATE(order_date_raw) IS NULL)
         OR order_date_raw IS NULL) AS dq_flag,
        ARRAY_TO_STRING(ARRAY_CONSTRUCT(
            IFF(order_id IS NULL,  'missing_order_id', NULL),
            IFF(customer_id IS NULL, 'missing_customer_id', NULL),
            IFF(payment_amount IS NULL, 'missing_payment_amount', NULL),
            IFF(order_date_raw IS NULL, 'missing_order_date', NULL)
        ), '|'),
        _source_file, :batch_id
    FROM json_deduped WHERE rn = 1;

    -- -----------------------------------------------------------------------
    -- Load STG_ORDER_ITEMS — XML
    -- -----------------------------------------------------------------------
    INSERT INTO STAGING.STG_ORDER_ITEMS (
        transaction_id, item_seq, client_id, sku, description,
        quantity, unit_price, line_total, currency, is_refund_line,
        dq_flag, dq_notes, _source_file, _batch_id
    )
    WITH xml_items AS (
        SELECT
            XMLGET(t.value, 'TransactionID'):"$"::STRING           AS transaction_id,
            i.index + 1                                            AS item_seq,
            NULLIF(TRIM(XMLGET(i.value, 'SKU'):"$"::STRING),  '')  AS sku,
            XMLGET(i.value, 'Description'):"$"::STRING             AS description,
            TRY_TO_NUMBER(XMLGET(i.value, 'Quantity'):"$"::STRING) AS quantity,
            TRY_TO_DECIMAL(XMLGET(i.value, 'UnitPrice'):"$"::STRING, 10, 2) AS unit_price,
            x._source_file
        FROM LANDING.CLIENT_A_TRANSACTIONS_XML x,
             LATERAL FLATTEN(input => x.raw_xml:"SalesData"."Transaction") t,
             LATERAL FLATTEN(input => t.value:"Items"."Item", mode => 'ARRAY') i
        WHERE NULLIF(TRIM(XMLGET(t.value,'TransactionID'):"$"::STRING),'') IS NOT NULL
    )
    SELECT
        transaction_id, item_seq, 'CLIENT_A', sku, description,
        quantity,
        unit_price,
        COALESCE(quantity, 0) * COALESCE(unit_price, 0) AS line_total,
        'USD',
        quantity < 0       AS is_refund_line,
        (sku IS NULL OR quantity <= 0 OR unit_price IS NULL OR unit_price <= 0) AS dq_flag,
        ARRAY_TO_STRING(ARRAY_CONSTRUCT(
            IFF(sku IS NULL, 'missing_sku', NULL),
            IFF(quantity < 0, 'negative_quantity', NULL),
            IFF(quantity = 0, 'zero_quantity', NULL),
            IFF(unit_price IS NULL OR unit_price <= 0, 'invalid_price', NULL)
        ), '|'),
        _source_file, :batch_id
    FROM xml_items;

    -- Load STG_ORDER_ITEMS — JSON
    INSERT INTO STAGING.STG_ORDER_ITEMS (
        transaction_id, item_seq, client_id, sku, description,
        quantity, unit_price, line_total, currency, is_refund_line,
        dq_flag, dq_notes, _source_file, _batch_id
    )
    WITH json_items AS (
        SELECT
            NULLIF(TRIM(t.value:id::STRING), '')     AS transaction_id,
            i.index + 1                              AS item_seq,
            NULLIF(TRIM(i.value:sku::STRING), '')    AS sku,
            i.value:description::STRING              AS description,
            i.value:qty::INT                         AS quantity,
            i.value:price:amount::DECIMAL(10,2)      AS unit_price,
            x._source_file
        FROM LANDING.CLIENT_C_TRANSACTIONS_JSON x,
             LATERAL FLATTEN(input => x.raw_json:transactions) t,
             LATERAL FLATTEN(input => t.value:items) i
        WHERE NULLIF(TRIM(t.value:id::STRING), '') IS NOT NULL
    )
    SELECT
        transaction_id, item_seq, 'CLIENT_B', sku, description,
        quantity, unit_price,
        COALESCE(quantity, 0) * COALESCE(unit_price, 0),
        'USD',
        quantity < 0,
        (sku IS NULL OR quantity <= 0 OR unit_price IS NULL),
        ARRAY_TO_STRING(ARRAY_CONSTRUCT(
            IFF(sku IS NULL, 'missing_sku', NULL),
            IFF(quantity < 0, 'negative_quantity', NULL),
            IFF(quantity = 0, 'zero_quantity', NULL),
            IFF(unit_price IS NULL, 'missing_price', NULL)
        ), '|'),
        _source_file, :batch_id
    FROM json_items;

    RETURN 'SP_LOAD_STG_TRANSACTIONS completed for batch: ' || :batch_id;
END;
$$;

-- ===========================================================================
-- SP: LOAD_STG_PAYMENTS
-- Source: LANDING.CLIENT_C_PAYMENTS
-- Rules:  BRD-01, BRD-07, BRD-08, BRD-12
-- ===========================================================================
CREATE OR REPLACE PROCEDURE SP_LOAD_STG_PAYMENTS(batch_id VARCHAR)
RETURNS VARCHAR
LANGUAGE SQL
EXECUTE AS CALLER
AS
$$
BEGIN
    -- Quarantine: negative amount NOT paired with REFUNDED status (BRD-08)
    INSERT INTO STAGING.QUARANTINE_PAYMENTS (
        quarantine_reason, rule_id,
        payment_id, order_id, payment_method, amount, currency, status,
        _client_id, _source_file, _file_row_number
    )
    SELECT
        'Negative amount without REFUNDED status — likely data entry error', 'BRD-08',
        payment_id, order_id, payment_method, amount, currency, status,
        'CLIENT_B', _source_file, _file_row_number
    FROM LANDING.CLIENT_C_PAYMENTS
    WHERE TRY_TO_DECIMAL(amount, 10, 2) < 0
      AND UPPER(TRIM(COALESCE(status,''))) != 'REFUNDED';

    -- Load clean payments (dedup + type cast)
    INSERT INTO STAGING.STG_PAYMENTS (
        payment_id, order_id, client_id, payment_method,
        amount, currency, status, is_refund,
        dq_flag, dq_notes,
        _source_file, _file_row_number, _batch_id
    )
    WITH deduped AS (
        SELECT *,
               ROW_NUMBER() OVER (
                   PARTITION BY payment_id
                   ORDER BY _file_row_number ASC
               ) AS rn
        FROM LANDING.CLIENT_C_PAYMENTS
        -- Exclude rows already quarantined
        WHERE NOT (TRY_TO_DECIMAL(amount, 10, 2) < 0
                   AND UPPER(TRIM(COALESCE(status,''))) != 'REFUNDED')
          AND NULLIF(TRIM(COALESCE(payment_id,'')), '') IS NOT NULL
    )
    SELECT
        TRIM(payment_id), TRIM(order_id), 'CLIENT_B',
        TRIM(payment_method),
        TRY_TO_DECIMAL(amount, 14, 2),
        TRIM(UPPER(COALESCE(currency, 'USD'))),
        TRIM(UPPER(status)),
        UPPER(TRIM(COALESCE(status,''))) = 'REFUNDED' AS is_refund,
        -- BRD-12: zero-amount settled payments get a flag but are kept
        (TRY_TO_DECIMAL(amount, 14, 2) = 0
         AND UPPER(TRIM(COALESCE(status,''))) = 'SETTLED') AS dq_flag,
        IFF(TRY_TO_DECIMAL(amount, 14, 2) = 0
            AND UPPER(TRIM(COALESCE(status,''))) = 'SETTLED',
            'zero_amount_settled_payment', NULL) AS dq_notes,
        _source_file, _file_row_number, :batch_id
    FROM deduped
    WHERE rn = 1;

    RETURN 'SP_LOAD_STG_PAYMENTS completed for batch: ' || :batch_id;
END;
$$;
