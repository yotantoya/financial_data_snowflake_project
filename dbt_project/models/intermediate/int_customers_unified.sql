{{
  config(
    materialized = 'ephemeral',
    tags         = ['intermediate', 'customers']
  )
}}

/*
  int_customers_unified
  ---------------------
  UNIONs Client A and Client B staged customers into a single canonical
  customer spine. Normalisation and BRD rules are already applied in
  the staging layer — this model only unions and adds a stable
  surrogate_key using dbt_utils.generate_surrogate_key().

  This model is ephemeral: it is inlined into downstream mart queries
  as a CTE and leaves no physical object in Snowflake.
*/

with client_a as (

    select * from {{ ref('stg_client_a__customers') }}

),

client_b as (

    select * from {{ ref('stg_client_b__customers') }}

),

unioned as (

    select
        {{ dbt_utils.generate_surrogate_key(['client_id', 'customer_id']) }} as surrogate_key,
        customer_id,
        client_id,
        first_name,
        last_name,
        full_name,
        email,
        email_valid,
        loyalty_tier,
        segment,
        signup_source,
        is_active,
        dq_flag,
        dq_notes,
        _source_file,
        _loaded_at,
        _transformed_at
    from client_a

    union all

    select
        {{ dbt_utils.generate_surrogate_key(['client_id', 'customer_id']) }} as surrogate_key,
        customer_id,
        client_id,
        first_name,
        last_name,
        full_name,
        email,
        email_valid,
        loyalty_tier,
        segment,
        signup_source,
        is_active,
        dq_flag,
        dq_notes,
        _source_file,
        _loaded_at,
        _transformed_at
    from client_b

)

select * from unioned
