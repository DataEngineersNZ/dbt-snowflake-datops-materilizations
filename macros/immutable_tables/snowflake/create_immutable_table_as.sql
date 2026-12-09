{% macro create_immutable_table_as(relation, create_statement, is_transient, data_retention_in_days, max_data_extension_in_days, enable_change_tracking, sql, model=none) -%}

{%- set column_defaults_exact = {} -%}
{%- set column_data_types_exact = {} -%}
{%- set column_defaults_upper = {} -%}
{%- set column_data_types_upper = {} -%}
{%- for column in (model.columns.values() if model else []) -%}
    {%- set default_value = column.get("config", {}).get("meta", {}).get("default", none) -%}
    {%- if default_value is not none -%}
        {%- if column.get("quote", false) -%}
            {#- quoted column: match the resolved query name exactly, case-sensitive -#}
            {%- do column_defaults_exact.update({column.name: default_value}) -%}
            {%- do column_data_types_exact.update({column.name: column.data_type}) -%}
        {%- else -%}
            {#- unquoted column: Snowflake folds to uppercase, so match case-insensitively -#}
            {%- do column_defaults_upper.update({column.name | upper: default_value}) -%}
            {%- do column_data_types_upper.update({column.name | upper: column.data_type}) -%}
        {%- endif -%}
    {%- endif -%}
{%- endfor -%}
{%- set has_defaults = (column_defaults_exact | length > 0) or (column_defaults_upper | length > 0) -%}

{{ create_statement }} {{ relation.include(database=(not temporary), schema=(not temporary)) }}
{% if has_defaults -%}
(
    {%- set query_columns = get_columns_in_query(sql) -%}
    {%- for column_name in query_columns %}
        {%- set default_value = column_defaults_exact.get(column_name, column_defaults_upper.get(column_name | upper, none)) -%}
        {%- set default_type = column_data_types_exact.get(column_name, column_data_types_upper.get(column_name | upper, none)) -%}
        {%- if default_value is not none -%}
            {{ adapter.quote(column_name) }} {{ default_type }} DEFAULT {{ default_value }}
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