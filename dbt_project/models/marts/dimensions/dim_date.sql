{{
  config(
    materialized  = 'table',
    schema        = 'PRESENTATION',
    tags          = ['marts', 'dimensions', 'date'],
    cluster_by    = ['year_number', 'month_number']
  )
}}

/*
  dim_date
  --------
  Pre-generated date spine from {{ var('start_date') }} to {{ var('end_date') }}.
  Uses dbt_date package for Snowflake-compatible date attribute generation.
  Unknown/sentinel row: date_sk = -1.

  date_sk is an integer in YYYYMMDD format — fast range-scan join to fact tables.
*/

with date_spine as (

    {{
        dbt_utils.date_spine(
            datepart = "day",
            start_date = "cast('" ~ var('start_date') ~ "' as date)",
            end_date   = "cast('" ~ var('end_date')   ~ "' as date)"
        )
    }}

),

dates as (

    select
        cast(date_day as date)                                              as calendar_date,
        to_number(to_char(cast(date_day as date), 'YYYYMMDD'))             as date_sk,
        year(cast(date_day as date))                                        as year_number,
        quarter(cast(date_day as date))                                     as quarter_number,
        month(cast(date_day as date))                                       as month_number,
        monthname(cast(date_day as date))                                   as month_name,
        'Q' || quarter(cast(date_day as date)) || ' ' || year(cast(date_day as date)) as quarter_name,
        weekiso(cast(date_day as date))                                     as week_of_year,
        dayofmonth(cast(date_day as date))                                  as day_of_month,
        dayofweek(cast(date_day as date))                                   as day_of_week,      -- 0=Sun in Snowflake
        dayname(cast(date_day as date))                                     as day_name,
        case when dayofweek(cast(date_day as date)) in (0, 6) then true else false end as is_weekend,

        -- Fiscal year (assume Apr-start fiscal; adjust as needed)
        case when month(cast(date_day as date)) >= 4
             then year(cast(date_day as date))
             else year(cast(date_day as date)) - 1
        end                                                                 as fiscal_year,
        case when month(cast(date_day as date)) >= 4
             then month(cast(date_day as date)) - 3
             else month(cast(date_day as date)) + 9
        end                                                                 as fiscal_month,

        -- Relative flags (useful for BI default filters)
        case when cast(date_day as date) = current_date() then true else false end  as is_today,
        case when cast(date_day as date) <= current_date() then true else false end as is_past_or_today

    from date_spine

),

unknown_sentinel as (

    select
        cast('1900-01-01' as date)  as calendar_date,
        -1                          as date_sk,
        -1 as year_number, -1 as quarter_number, -1 as month_number,
        'Unknown'                   as month_name,
        'Unknown'                   as quarter_name,
        -1 as week_of_year, -1 as day_of_month, -1 as day_of_week,
        'Unknown'                   as day_name,
        false                       as is_weekend,
        -1 as fiscal_year, -1 as fiscal_month,
        false                       as is_today,
        false                       as is_past_or_today

)

select * from unknown_sentinel
union all
select * from dates
