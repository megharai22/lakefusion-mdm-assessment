USE SCHEMA LAKEFUSION_MDM.CATALOG;

CREATE OR REPLACE FUNCTION CLEAN_TEXT(input_text VARCHAR)
RETURNS VARCHAR LANGUAGE SQL
AS $$
  TRIM(REGEXP_REPLACE(LOWER(COALESCE(input_text, '')), '[^a-z0-9]+', ' '))
$$;

CREATE OR REPLACE FUNCTION COLOR_KEY(input_color VARCHAR)
RETURNS VARCHAR LANGUAGE SQL
AS $$
  TRIM(REGEXP_REPLACE(
      REGEXP_REPLACE(' ' || CLEAN_TEXT(input_color) || ' ',
        ' (core|optical|tnf|stonewash|rinse|blueprint) ', ' '),
    ' +', ' '))
$$;

CREATE OR REPLACE VIEW STANDARDIZED_PRODUCTS AS
WITH source_rows AS (
  SELECT 'StyleHaus' AS source_catalog, sku AS source_sku, product_name, brand,
         category, description, TRY_TO_DECIMAL(price, 12, 2) AS price,
         color, size, material, TRY_TO_BOOLEAN(in_stock) AS in_stock,
         TRY_TO_TIMESTAMP_NTZ(updated_at) AS updated_at
  FROM RAW_STYLEHAUS
  UNION ALL
  SELECT 'UrbanThread', product_code, title, manufacturer, type, details,
         TRY_TO_DECIMAL(retail_price, 12, 2), colour, dimensions, fabric,
         CASE LOWER(TRIM(availability))
           WHEN 'in stock' THEN TRUE WHEN 'out of stock' THEN FALSE
         END,
         TRY_TO_TIMESTAMP_NTZ(last_modified)
  FROM RAW_URBANTHREAD
), normalized AS (
  SELECT *, source_catalog || ':' || source_sku AS source_id,
         REGEXP_REPLACE(CLEAN_TEXT(brand), ' ', '') AS brand_token,
         REGEXP_REPLACE(
           REGEXP_REPLACE(CLEAN_TEXT(size), '^us ([0-9]+)$', '\\1'),
           ' ', '') AS size_token,
         TRIM(REPLACE(REPLACE(REPLACE(
           ' ' || COLOR_KEY(color) || ' ', ' wht ', ' white '),
           ' blk ', ' black '), ' gry ', ' grey ')) AS color_token,
         TRIM(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(REPLACE(
           ' ' || CLEAN_TEXT(product_name) || ' ', ' airmax ', ' air max '),
           ' airforce ', ' air force '), ' jkt ', ' jacket '),
           ' blk ', ' black '), ' wht ', ' white '), ' gry ', ' grey ')) AS name_token
  FROM source_rows
)
SELECT *,
       CASE brand_token WHEN 'hokaoneone' THEN 'hoka' ELSE brand_token END AS brand_key,
       NULLIF(size_token, '') AS size_key,
       NULLIF(CASE color_token
         WHEN 'navy blue' THEN 'navy'
         WHEN 'habana brown' THEN 'habana'
         WHEN 'medium stonewash' THEN 'medium wash'
         ELSE color_token END, '') AS color_key
FROM normalized;
