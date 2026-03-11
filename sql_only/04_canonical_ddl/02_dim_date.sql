-- =============================================================================
-- 04_canonical_ddl / 02_dim_date.sql
-- Purpose : Pre-generated date dimension spanning 2020-01-01 to 2030-12-31.
--           Date SK = YYYYMMDD integer (deterministic, no sequence needed).
--           Includes an "Unknown" sentinel row (date_sk = -1).
-- =============================================================================

USE DATABASE FINANCIAL_DW_DEV;
USE SCHEMA   PRESENTATION;
USE WAREHOUSE TRANSFORM_WH;

CREATE TABLE IF NOT EXISTS DIM_DATE (
    date_sk          INT            NOT NULL COMMENT 'Surrogate key: YYYYMMDD integer',
    calendar_date    DATE           NOT NULL,
    year             INT,
    quarter          INT            COMMENT '1–4',
    month            INT            COMMENT '1–12',
    month_name       VARCHAR(9),
    week_of_year     INT,
    day_of_month     INT,
    day_of_week      INT            COMMENT '0=Sunday, 6=Saturday',
    day_name         VARCHAR(9),
    is_weekend       BOOLEAN,
    is_holiday       BOOLEAN        DEFAULT FALSE COMMENT 'Placeholder — populate via holiday calendar feed',
    fiscal_year      INT            COMMENT 'Same as calendar year unless org has non-calendar fiscal year',
    fiscal_quarter   INT,
    CONSTRAINT pk_dim_date PRIMARY KEY (date_sk)
)
CLUSTER BY (year, month)
DATA_RETENTION_TIME_IN_DAYS = 7
COMMENT = 'Conformed date dimension — pre-generated 2020–2030. Unknown member at date_sk=-1.';

-- ---------------------------------------------------------------------------
-- Insert Unknown sentinel row
-- ---------------------------------------------------------------------------
INSERT INTO DIM_DATE
    (date_sk, calendar_date, year, quarter, month, month_name,
     week_of_year, day_of_month, day_of_week, day_name,
     is_weekend, is_holiday, fiscal_year, fiscal_quarter)
SELECT -1, '1900-01-01'::DATE, -1, -1, -1, 'Unknown',
       -1, -1, -1, 'Unknown',
       FALSE, FALSE, -1, -1
WHERE NOT EXISTS (SELECT 1 FROM DIM_DATE WHERE date_sk = -1);

-- ---------------------------------------------------------------------------
-- Populate date rows 2020-01-01 → 2030-12-31 using a recursive CTE
-- ---------------------------------------------------------------------------
INSERT INTO DIM_DATE
    (date_sk, calendar_date, year, quarter, month, month_name,
     week_of_year, day_of_month, day_of_week, day_name,
     is_weekend, is_holiday, fiscal_year, fiscal_quarter)
WITH RECURSIVE date_spine AS (
    SELECT '2020-01-01'::DATE AS d
    UNION ALL
    SELECT DATEADD(DAY, 1, d) FROM date_spine WHERE d < '2030-12-31'::DATE
)
SELECT
    TO_NUMBER(TO_CHAR(d, 'YYYYMMDD'))       AS date_sk,
    d                                        AS calendar_date,
    YEAR(d)                                  AS year,
    QUARTER(d)                               AS quarter,
    MONTH(d)                                 AS month,
    TO_CHAR(d, 'MMMM')                       AS month_name,
    WEEKOFYEAR(d)                            AS week_of_year,
    DAY(d)                                   AS day_of_month,
    DAYOFWEEK(d)                             AS day_of_week,  -- 0=Sun
    DAYNAME(d)                               AS day_name,
    DAYOFWEEK(d) IN (0, 6)                   AS is_weekend,
    FALSE                                    AS is_holiday,   -- update via holiday feed
    YEAR(d)                                  AS fiscal_year,
    QUARTER(d)                               AS fiscal_quarter
FROM date_spine
WHERE NOT EXISTS (
    SELECT 1 FROM DIM_DATE dd
    WHERE dd.date_sk = TO_NUMBER(TO_CHAR(d, 'YYYYMMDD'))
);
