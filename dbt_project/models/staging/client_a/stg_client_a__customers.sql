{{
  config(
    materialized = 'view',
    schema       = 'STAGING',
    tags         = ['staging', 'client_a', 'customers']
  )
}}

/*
  stg_client_a__customers
  -----------------------
  Casts raw VARCHAR LANDING columns to typed fields.
  Applies:
    BRD-01 : deduplicate on customer_id (latest _loaded_at wins)
    BRD-02 : validate email with regex → email_valid flag
    BRD-03 : normalise loyalty_tier to UPPER(TRIM(...))
    BRD-04 : rows with NULL customer_id excluded (quarantined upstream)
*/

with source as (

    select *
    from {{ source('client_a_csv', 'CLIENT_A_CUSTOMERS') }}

),

deduped as (

    select *,
           row_number() over (
               partition by customer_id
               order by _loaded_at desc
           ) as _row_num
    from source
    where customer_id is not null           -- BRD-04: exclude null keys

),

final as (

    select
        customer_id,
        'CLIENT_A'                                                          as client_id,
        trim(first_name)                                                    as first_name,
        -- BRD-10 / XML schema drift handled in XML staging model
        coalesce(nullif(trim(last_name), ''), 'Unknown')                   as last_name,
        trim(first_name) || ' ' || coalesce(nullif(trim(last_name),''),'Unknown') as full_name,

        lower(trim(email))                                                  as email,
        -- BRD-02: basic RFC-5322 local@domain.tld check
        case
            when lower(trim(email)) regexp '^[a-z0-9._%+\-]+@[a-z0-9.\-]+\.[a-z]{2,}$'
            then true
            else false
        end                                                                 as email_valid,

        -- BRD-03: normalise tier
        upper(trim(loyalty_tier))                                           as loyalty_tier,

        trim(segment)                                                       as segment,
        trim(signup_source)                                                 as signup_source,

        case
            when upper(trim(is_active)) in ('TRUE','1','YES','ACTIVE') then true
            else false
        end                                                                 as is_active,

        -- DQ flag: any soft-quality issue
        case
            when lower(trim(email)) not regexp '^[a-z0-9._%+\-]+@[a-z0-9.\-]+\.[a-z]{2,}$'
                 then true
            when upper(trim(loyalty_tier)) not in ('BRONZE','SILVER','GOLD','PLATINUM')
                 then true
            else false
        end                                                                 as dq_flag,

        case
            when lower(trim(email)) not regexp '^[a-z0-9._%+\-]+@[a-z0-9.\-]+\.[a-z]{2,}$'
                 then 'Invalid email format'
            when upper(trim(loyalty_tier)) not in ('BRONZE','SILVER','GOLD','PLATINUM')
                 then 'Unrecognised loyalty_tier: ' || coalesce(loyalty_tier, 'NULL')
            else null
        end                                                                 as dq_notes,

        _source_file,
        _loaded_at,
        current_timestamp()                                                 as _transformed_at

    from deduped
    where _row_num = 1

)

select * from final
