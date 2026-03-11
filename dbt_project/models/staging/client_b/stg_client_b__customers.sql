{{
  config(
    materialized = 'view',
    schema       = 'STAGING',
    tags         = ['staging', 'client_b', 'customers']
  )
}}

/*
  stg_client_b__customers
  -----------------------
  Mirrors stg_client_a__customers but reads from LANDING.CLIENT_C_CUSTOMERS.
  Per BRD-13: folder is labelled "Client B"; file headers say "ClientC".
  All rows are tagged client_id = 'CLIENT_B'.
*/

with source as (

    select *
    from {{ source('client_b_csv', 'CLIENT_C_CUSTOMERS') }}

),

deduped as (

    select *,
           row_number() over (
               partition by customer_id
               order by _loaded_at desc
           ) as _row_num
    from source
    where customer_id is not null

),

final as (

    select
        customer_id,
        'CLIENT_B'                                                          as client_id,
        trim(first_name)                                                    as first_name,
        coalesce(nullif(trim(last_name), ''), 'Unknown')                   as last_name,
        trim(first_name) || ' ' || coalesce(nullif(trim(last_name),''),'Unknown') as full_name,

        lower(trim(email))                                                  as email,
        case
            when lower(trim(email)) regexp '^[a-z0-9._%+\-]+@[a-z0-9.\-]+\.[a-z]{2,}$'
            then true else false
        end                                                                 as email_valid,

        upper(trim(loyalty_tier))                                           as loyalty_tier,
        trim(segment)                                                       as segment,
        trim(signup_source)                                                 as signup_source,

        case
            when upper(trim(is_active)) in ('TRUE','1','YES','ACTIVE') then true
            else false
        end                                                                 as is_active,

        case
            when lower(trim(email)) not regexp '^[a-z0-9._%+\-]+@[a-z0-9.\-]+\.[a-z]{2,}$' then true
            when upper(trim(loyalty_tier)) not in ('BRONZE','SILVER','GOLD','PLATINUM')       then true
            else false
        end                                                                 as dq_flag,

        case
            when lower(trim(email)) not regexp '^[a-z0-9._%+\-]+@[a-z0-9.\-]+\.[a-z]{2,}$'
                 then 'Invalid email format'
            when upper(trim(loyalty_tier)) not in ('BRONZE','SILVER','GOLD','PLATINUM')
                 then 'Unrecognised loyalty_tier: ' || coalesce(loyalty_tier,'NULL')
            else null
        end                                                                 as dq_notes,

        _source_file,
        _loaded_at,
        current_timestamp()                                                 as _transformed_at

    from deduped
    where _row_num = 1

)

select * from final
