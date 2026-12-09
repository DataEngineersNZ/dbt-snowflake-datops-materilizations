{% macro create_immutable_table_as(relation, create_statement, is_transient, data_retention_in_days, max_data_extension_in_days, enable_change_tracking, sql, model=none) -%}

{%- set column_defaults = {} -%}
{%- set column_data_types = {} -%}
{%- for column in (model.columns.values() if model else []) -%}
    {%- set default_value = column.get("config", {}).get("meta", {}).get("default", none) -%}
    {%- if default_value is not none -%}
        {%- do column_defaults.update({column.name | upper: default_value}) -%}
        {%- do column_data_types.update({column.name | upper: column.data_type}) -%}
    {%- endif -%}
{%- endfor -%}

{{ create_statement }} {{ relation.include(database=(not temporary), schema=(not temporary)) }}
{% if column_defaults | length > 0 -%}
(
    {%- set query_columns = get_columns_in_query(sql) -%}
    {%- for column_name in query_columns %}
        {%- set default_value = column_defaults.get(column_name | upper, none) -%}
        {%- if default_value is not none -%}
            {{ adapter.quote(column_name) }} {{ column_data_types.get(column_name | upper) }} DEFAULT {{ default_value }}
        {%- else -%}
            {{ adapter.quote(column_name) }}
        {%- endif -%}
        {{- ',' if not loop.last -}}
    {% endfor %}
)
{%- endif %}
{% if not is_transient -%}
{%- if data_retention_in_days is not none -%}

    data_retention_time_in_days = {{ data_retention_in_days }}
{%- endif -%}
{% if max_data_extension_in_days is not none -%}

    max_data_extension_time_in_days = {{ max_data_extension_in_days }}
{%- endif -%}
{%- endif -%}
    change_tracking = {{ 'TRUE' if enable_change_tracking else 'FALSE' }}
as
    {{ sql }}
;

{% endmacro %}