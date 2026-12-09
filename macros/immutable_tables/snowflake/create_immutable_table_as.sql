{% macro create_immutable_table_as(relation, create_statement, is_transient, data_retention_in_days, max_data_extension_in_days, enable_change_tracking, sql, model=none) -%}

{%- set columns = model.columns.values() if model else [] -%}
{%- set has_defaults = columns | selectattr("config.meta.default", "defined") | list | length > 0 -%}

{{ create_statement }} {{ relation.include(database=(not temporary), schema=(not temporary)) }}
{% if has_defaults -%}
(
    {%- for column in columns %}
        {%- set default_value = column.get("config", {}).get("meta", {}).get("default", none) -%}
        {%- if default_value is not none -%}
            {{ column.name }} {{ column.data_type }} DEFAULT {{ default_value }}
        {%- else -%}
            {{ column.name }}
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