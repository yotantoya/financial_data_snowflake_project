{% macro grant_select_to_analyst(model) %}

/*
  grant_select_to_analyst(model)
  ------------------------------
  Post-hook macro: grants SELECT on a mart table to the analyst roles.
  Called automatically via dbt_project.yml post-hook on all mart models.

  Roles granted:
    - ROLE_ANALYST_READ    : all analysts (masked PII per DDM policies)
    - ROLE_FINANCE_ANALYST : finance team (unmasked payment amounts)
*/

{% set sql %}
    GRANT SELECT ON {{ model }} TO ROLE ROLE_ANALYST_READ;
    GRANT SELECT ON {{ model }} TO ROLE ROLE_FINANCE_ANALYST;
{% endset %}

{% do run_query(sql) %}
{% do log("Granted SELECT on " ~ model ~ " to analyst roles", info=true) %}

{% endmacro %}
