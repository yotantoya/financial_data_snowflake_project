{% test not_negative_when_not_refund(model, column_name, refund_column='is_refund', dq_column='dq_flag') %}

/*
  Generic test: not_negative_when_not_refund
  ------------------------------------------
  Asserts that for rows where is_refund = FALSE and dq_flag = FALSE,
  the specified amount column is not negative.

  Implements BRD-07/08 as a reusable generic test.

  Usage in schema.yml:
    - name: payment_amount
      tests:
        - not_negative_when_not_refund

  Returns: rows that violate the assertion.
*/

select {{ column_name }}, {{ refund_column }}, {{ dq_column }}
from {{ model }}
where {{ refund_column }} = false
  and {{ dq_column }}     = false
  and {{ column_name }}   < 0

{% endtest %}
