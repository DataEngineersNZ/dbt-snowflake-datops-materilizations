-- Fails if the Python stored procedure does not exist with the expected language/signature
SELECT 1
WHERE NOT EXISTS (
    SELECT 1
    FROM {{ target.database }}.INFORMATION_SCHEMA.PROCEDURES
    WHERE PROCEDURE_SCHEMA = '{{ target.schema }}'
      AND PROCEDURE_NAME = 'TEST_STORED_PROCEDURE_PYTHON'
      AND PROCEDURE_LANGUAGE = 'PYTHON'
      AND ARGUMENT_SIGNATURE = '(INPUT_VAL VARCHAR)'
)
