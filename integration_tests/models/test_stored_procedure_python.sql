{{ config(
    materialized='stored_procedure',
    meta={
        'preferred_language': 'python',
        'parameters': 'input_val VARCHAR',
        'return_type': 'VARCHAR',
        'execute_as': 'caller',
        'runtime_version': '3.11',
        'packages': ['snowflake-snowpark-python'],
        'handler_name': 'main'
    }
) }}

def main(session, input_val):
    return input_val
