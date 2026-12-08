/*
  This materialization is used for creating stored procedure objects.
  The idea behind this materialization is for ability to define create stored procedure statements and have dbt use the necessary logic
  of deploying the stored procedure in a consistent manner and logic.
  Adapted from https://github.com/venkatra/dbt_hacks

*/
{%- materialization stored_procedure, adapter='snowflake' -%}
  {%- set preferred_language = dbt_dataengineers_materializations.config_meta_get('preferred_language', 'SQL') -%}
  {%- set parameters = dbt_dataengineers_materializations.config_meta_get('parameters', '') -%}
  {%- set identifier = dbt_dataengineers_materializations.config_meta_get('override_name', model['alias'] ) -%}
  {%- set return_type = dbt_dataengineers_materializations.config_meta_get('return_type', 'varchar' ) -%}
  {%- set execute_as = dbt_dataengineers_materializations.config_meta_get('execute_as', 'owner' ) -%}
  {%- set include_copy_grants = dbt_dataengineers_materializations.config_meta_get('include_copy_grants', true) -%}

  /* python-only properties */
  {%- set runtime_version = dbt_dataengineers_materializations.config_meta_get('runtime_version', none) -%}
  {%- set packages = dbt_dataengineers_materializations.config_meta_get('packages', none) -%}
  {%- set external_access_integrations = dbt_dataengineers_materializations.config_meta_get('external_access_integrations', []) %}
  {%- set external_access_integrations_refs = dbt_dataengineers_materializations.config_meta_get('external_access_integrations_refs', []) %}
  {%- set secrets = dbt_dataengineers_materializations.config_meta_get('secrets', none) %}
  {%- set handler_name = dbt_dataengineers_materializations.config_meta_get('handler_name', none) -%}
  {%- set imports = dbt_dataengineers_materializations.config_meta_get('imports', none) -%}
  {% if imports is not none -%}
    {% if imports|length == 0 %}
        {% set imports = none %}
    {% endif %}
  {% endif %}
  {% for integration in external_access_integrations_refs %}
    {% set integration_relation = dbt_dataengineers_materializations.resolve_relation_ref(integration) %}
    {% set integration_name = integration_relation.identifier ~ "_" ~  target.name|replace('local-dev', database|replace(var('target_database_replacement'), ''))|replace('-', '_')   %}
    {% do external_access_integrations.append(integration_name) %}
  {% endfor %}
  {% if external_access_integrations|length == 0 %}
    {% set external_access_integrations = none %}
  {% endif %}
  {% if preferred_language|upper == 'PYTHON' %}
    {% if runtime_version is none %}
      {% do exceptions.raise_compiler_error("stored_procedure " ~ identifier ~ ": 'runtime_version' is required when preferred_language is 'python'.") %}
    {% endif %}
    {% if handler_name is none %}
      {% do exceptions.raise_compiler_error("stored_procedure " ~ identifier ~ ": 'handler_name' is required when preferred_language is 'python'.") %}
    {% endif %}
  {% endif %}
  /* end python-only properties */

  {%- set target_relation = api.Relation.create( identifier=identifier, schema=schema, database=database) -%}

  -- setup
  {{ run_hooks(pre_hooks, inside_transaction=False) }}

  -- BEGIN happens here:
  {{ run_hooks(pre_hooks, inside_transaction=True) }}

      --------------------------------------------------------------------------------------------------------------------
  -- build model

  {% set copy_grants_statement = "" %}
  {% if include_copy_grants %}
       {% set copy_grants_statement = "copy grants" %}
  {% endif %}

  {% call statement('main') -%}
    {% if preferred_language|upper == 'PYTHON' %}
      {{ dbt_dataengineers_materializations.snowflake_create_python_stored_procedure_statement(target_relation, copy_grants_statement, parameters, return_type, runtime_version, packages, external_access_integrations, secrets, handler_name, imports, execute_as, sql) }}
    {% else %}
      {{ dbt_dataengineers_materializations.snowflake_create_stored_procedure_statement(target_relation, copy_grants_statement, preferred_language, parameters, return_type, execute_as, sql) }}
    {% endif %}
  {%- endcall %}

      --------------------------------------------------------------------------------------------------------------------
  -- build model
  {{ run_hooks(post_hooks, inside_transaction=True) }}

  -- `COMMIT` happens here
  {{ adapter.commit() }}
  {{ run_hooks(post_hooks, inside_transaction=False) }}

  -- return
  {{ return({'relations': [target_relation]}) }}

{%- endmaterialization -%}
