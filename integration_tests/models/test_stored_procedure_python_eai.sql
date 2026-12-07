{{ config(
    materialized='stored_procedure',
    tags=['requires_account_admin'],
    meta={
        'preferred_language': 'python',
        'parameters': '',
        'return_type': 'VARCHAR',
        'execute_as': 'caller',
        'runtime_version': '3.11',
        'packages': ['snowflake-snowpark-python', 'requests'],
        'handler_name': 'main',
        'external_access_integrations_refs': ['test_external_access_integration']
    }
) }}

-- depends_on: {{ ref('test_external_access_integration') }}
-- Not run in standard CI (tagged requires_account_admin): CREATE EXTERNAL ACCESS
-- INTEGRATION (the referenced test_external_access_integration model) requires the
-- CREATE INTEGRATION privilege, granted to ACCOUNTADMIN only by default. Still
-- exercised by `dbt parse`/`dbt compile` so the python + external_access_integrations
-- branch gets dbt 2.0 (Fusion) compile-time coverage, mirroring
-- test_external_access_integration.sql's own rationale.
def main(session):
    return 'ok'
