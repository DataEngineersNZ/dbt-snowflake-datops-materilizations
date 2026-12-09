-- Fails if the DEFAULT clause was not applied to the configured column
SELECT 1
WHERE NOT EXISTS (
    SELECT 1
    FROM {{ target.database }}.INFORMATION_SCHEMA.COLUMNS
    WHERE TABLE_SCHEMA = '{{ target.schema }}'
      AND TABLE_NAME = 'TEST_IMMUTABLE_TABLE_DEFAULTS'
      AND COLUMN_NAME = 'STATUS'
      AND COLUMN_DEFAULT = '''pending'''
)
