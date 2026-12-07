{%- macro snowflake_create_python_stored_procedure_statement(relation, copy_grants_statement, parameters, return_type, runtime_version, packages, external_access_integrations, secrets, handler_name, imports, execute_as, statement) -%}

    {{ log("Creating Python Stored Procedure " ~ relation) }}
create or replace procedure {{ relation.include(database=(not temporary), schema=(not temporary)) }}({{ parameters }})
{{ copy_grants_statement }}
returns {{ return_type }}
language python
runtime_version = '{{ runtime_version }}'
{% if imports is not none -%}
imports = ('{{ imports|join('\', \'') }}')
{%- endif %}
{% if packages is not none -%}
packages = ('{{ packages|join('\', \'') }}')
{%- endif %}
handler = '{{ handler_name }}'
{% if external_access_integrations is not none %}
external_access_integrations = ({{ external_access_integrations|join(', ') }})
{%- endif %}
{% if secrets is not none %}
secrets = ({{ secrets|join(', ') }})
{%- endif %}
execute as {{ execute_as }}
AS
$$
{{ statement }}
$$
;

{%- endmacro -%}
