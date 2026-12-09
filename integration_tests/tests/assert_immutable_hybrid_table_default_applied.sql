-- Fails if the DEFAULT clause was not applied to the configured column on the hybrid table
SELECT 1
WHERE NOT EXISTS (
    SELECT 1
    FROM {{ target.database }}.INFORMATION_SCHEMA.COLUMNS
    WHERE TABLE_SCHEMA = '{{ target.schema }}'
      AND TABLE_NAME = 'TEST_IMMUTABLE_HYBRID_TABLE'
      AND COLUMN_NAME = 'STATUS'
      AND COLUMN_DEFAULT = '''active'''
)
