{% macro apply_cluster_keys(model) %}

/*
  apply_cluster_keys(model)
  -------------------------
  Post-hook macro: applies the correct CLUSTER BY expression to each
  fact table after it is created or incrementally refreshed.

  Snowflake automatic clustering re-clusters on DML; explicit ALTER TABLE
  CLUSTER BY is idempotent and safe to call on every run.

  Mapping:
    fct_transactions  → (order_date_sk, client_sk)
    fct_order_items   → (order_date_sk, client_sk)
    (all others)      → no-op
*/

{% set model_name = model.name | lower %}

{% if model_name == 'fct_transactions' %}
    {% set cluster_sql %}
        ALTER TABLE {{ model }} CLUSTER BY (order_date_sk, client_sk);
    {% endset %}
    {% do run_query(cluster_sql) %}
    {% do log("Applied CLUSTER BY (order_date_sk, client_sk) to " ~ model, info=true) %}

{% elif model_name == 'fct_order_items' %}
    {% set cluster_sql %}
        ALTER TABLE {{ model }} CLUSTER BY (order_date_sk, client_sk);
    {% endset %}
    {% do run_query(cluster_sql) %}
    {% do log("Applied CLUSTER BY (order_date_sk, client_sk) to " ~ model, info=true) %}

{% else %}
    {% do log("No cluster key defined for " ~ model_name ~ " — skipping", info=true) %}
{% endif %}

{% endmacro %}
