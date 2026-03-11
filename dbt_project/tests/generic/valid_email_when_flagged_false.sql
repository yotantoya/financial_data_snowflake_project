{% test valid_email_when_flagged_false(model, column_name) %}

/*
  Generic test: valid_email_when_flagged_false
  --------------------------------------------
  Asserts that for every row where dq_flag = FALSE (i.e., the row passed
  all data quality checks), the email column matches a valid RFC-5322
  simplified pattern.

  Usage in schema.yml:
    - name: email
      tests:
        - valid_email_when_flagged_false

  Returns: rows that violate the assertion (test FAILs if any rows returned).
*/

select {{ column_name }}, dq_flag
from {{ model }}
where dq_flag = false
  and {{ column_name }} is not null
  and not (lower(trim({{ column_name }}))
           regexp '^[a-z0-9._%+\\-]+@[a-z0-9.\\-]+\\.[a-z]{2,}$')

{% endtest %}
