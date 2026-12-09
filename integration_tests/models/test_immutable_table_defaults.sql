{{ config(materialized='immutable_table') }}

SELECT
    1 AS id,
    'test_record' AS status
