USE SCHEMA LAKEFUSION_MDM.CATALOG;

CREATE OR REPLACE TABLE PRODUCT_MEMBERSHIP AS
WITH confirmed AS (
  SELECT stylehaus_id, urbanthread_id,
         LEAST(stylehaus_id, urbanthread_id) AS group_key,
         match_score, decision_reason
  FROM PRODUCT_MATCHES WHERE decision = 'MATCH'
), mapped AS (
  SELECT stylehaus_id AS source_id, group_key, match_score, decision_reason FROM confirmed
  UNION ALL
  SELECT urbanthread_id, group_key, match_score, decision_reason FROM confirmed
), assigned AS (
  SELECT p.*, COALESCE(m.group_key, p.source_id) AS group_key,
         m.match_score, COALESCE(m.decision_reason, 'No confirmed link') AS link_reason
  FROM STANDARDIZED_PRODUCTS p LEFT JOIN mapped m ON p.source_id = m.source_id
)
SELECT *,
       'P-' || MD5(group_key) AS product_id,
       FIRST_VALUE(source_id) OVER (PARTITION BY group_key ORDER BY updated_at DESC NULLS LAST, source_id) AS master_source_id,
       IFF(source_id = master_source_id, 'MASTER', 'CHILD') AS record_role
FROM assigned;

CREATE OR REPLACE TABLE GOLD_PRODUCTS AS
WITH ranked AS (
 SELECT *,
        ROW_NUMBER() OVER (PARTITION BY product_id ORDER BY product_name, updated_at DESC NULLS LAST, source_id) AS product_name_rank,
        ROW_NUMBER() OVER (PARTITION BY product_id ORDER BY description, updated_at DESC NULLS LAST, source_id) AS description_rank,
        ROW_NUMBER() OVER (PARTITION BY product_id ORDER BY price, updated_at DESC NULLS LAST, source_id) AS price_rank,
        ROW_NUMBER() OVER (PARTITION BY product_id ORDER BY brand, updated_at DESC NULLS LAST, source_id) AS brand_rank,
        ROW_NUMBER() OVER (PARTITION BY product_id ORDER BY category, updated_at DESC NULLS LAST, source_id) AS category_rank,
        ROW_NUMBER() OVER (PARTITION BY product_id ORDER BY color, updated_at DESC NULLS LAST, source_id) AS color_rank,
        ROW_NUMBER() OVER (PARTITION BY product_id ORDER BY size, updated_at DESC NULLS LAST, source_id) AS size_rank,
        ROW_NUMBER() OVER (PARTITION BY product_id ORDER BY material, updated_at DESC NULLS LAST, source_id) AS material_rank,
        ROW_NUMBER() OVER (PARTITION BY product_id ORDER BY in_stock, updated_at DESC NULLS LAST, source_id) AS in_stock_rank,
        ROW_NUMBER() OVER (PARTITION BY product_id ORDER BY updated_at, updated_at DESC NULLS LAST, source_id) AS updated_at_rank
 FROM PRODUCT_MEMBERSHIP
)
SELECT product_id, MIN(master_source_id) AS master_source_id,
       'Latest source updated_at; source ID breaks ties' AS master_selection_reason,
       ARRAY_AGG(OBJECT_CONSTRUCT_KEEP_NULL(
         'source', source_catalog, 'sku', source_sku, 'role', record_role,
         'match_score', match_score, 'link_reason', link_reason
       )) WITHIN GROUP (ORDER BY source_id) AS source_records,
       MAX(IFF(product_name_rank = 1, product_name, NULL)) AS product_name,
       MAX(IFF(description_rank = 1, description, NULL)) AS description,
       MAX(IFF(price_rank = 1, price, NULL)) AS price,
       MAX(IFF(brand_rank = 1, brand, NULL)) AS brand,
       MAX(IFF(category_rank = 1, category, NULL)) AS category,
       MAX(IFF(color_rank = 1, color, NULL)) AS color,
       MAX(IFF(size_rank = 1, size, NULL)) AS size,
       MAX(IFF(material_rank = 1, material, NULL)) AS material,
       BOOLOR_AGG(IFF(in_stock_rank = 1, in_stock, NULL)) AS in_stock,
       MAX(IFF(updated_at_rank = 1, updated_at, NULL)) AS updated_at,
       OBJECT_CONSTRUCT_KEEP_NULL(
         'product_name', PARSE_JSON(MAX(IFF(product_name_rank = 1 AND product_name IS NOT NULL,
           TO_JSON(OBJECT_CONSTRUCT('source', source_catalog, 'sku', source_sku)), NULL))),
         'description', PARSE_JSON(MAX(IFF(description_rank = 1 AND description IS NOT NULL,
           TO_JSON(OBJECT_CONSTRUCT('source', source_catalog, 'sku', source_sku)), NULL))),
         'price', PARSE_JSON(MAX(IFF(price_rank = 1 AND price IS NOT NULL,
           TO_JSON(OBJECT_CONSTRUCT('source', source_catalog, 'sku', source_sku)), NULL))),
         'brand', PARSE_JSON(MAX(IFF(brand_rank = 1 AND brand IS NOT NULL,
           TO_JSON(OBJECT_CONSTRUCT('source', source_catalog, 'sku', source_sku)), NULL))),
         'category', PARSE_JSON(MAX(IFF(category_rank = 1 AND category IS NOT NULL,
           TO_JSON(OBJECT_CONSTRUCT('source', source_catalog, 'sku', source_sku)), NULL))),
         'color', PARSE_JSON(MAX(IFF(color_rank = 1 AND color IS NOT NULL,
           TO_JSON(OBJECT_CONSTRUCT('source', source_catalog, 'sku', source_sku)), NULL))),
         'size', PARSE_JSON(MAX(IFF(size_rank = 1 AND size IS NOT NULL,
           TO_JSON(OBJECT_CONSTRUCT('source', source_catalog, 'sku', source_sku)), NULL))),
         'material', PARSE_JSON(MAX(IFF(material_rank = 1 AND material IS NOT NULL,
           TO_JSON(OBJECT_CONSTRUCT('source', source_catalog, 'sku', source_sku)), NULL))),
         'in_stock', PARSE_JSON(MAX(IFF(in_stock_rank = 1 AND in_stock IS NOT NULL,
           TO_JSON(OBJECT_CONSTRUCT('source', source_catalog, 'sku', source_sku)), NULL))),
         'updated_at', PARSE_JSON(MAX(IFF(updated_at_rank = 1 AND updated_at IS NOT NULL,
           TO_JSON(OBJECT_CONSTRUCT('source', source_catalog, 'sku', source_sku)), NULL)))
       ) AS field_lineage
FROM ranked GROUP BY product_id;

CREATE OR REPLACE VIEW POTENTIAL_PRODUCT_MATCHES AS
SELECT * FROM PRODUCT_MATCHES WHERE decision = 'POTENTIAL_MATCH';
