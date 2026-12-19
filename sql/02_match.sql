USE SCHEMA LAKEFUSION_MDM.CATALOG;

-- Learn a sparse TF-IDF embedding from the supplied catalog in Snowflake.
-- Character 3-grams give reordered, shortened, or partially different titles shared features.
CREATE OR REPLACE TABLE PRODUCT_EMBEDDINGS AS
WITH documents AS (
  SELECT source_id, LOWER(TRIM(name_token)) AS title
  FROM STANDARDIZED_PRODUCTS
), counts AS (
  SELECT d.source_id, SUBSTR(d.title, offsets.value::INTEGER + 1, 3) AS feature,
         COUNT(*) AS frequency
  FROM documents d,
       LATERAL FLATTEN(INPUT => ARRAY_GENERATE_RANGE(0, GREATEST(LENGTH(d.title) - 2, 0))) offsets
  GROUP BY d.source_id, feature
), idf AS (
  SELECT feature, LN((1.0 + (SELECT COUNT(*) FROM documents)) / (1.0 + COUNT(*))) + 1.0 AS idf_score
  FROM counts GROUP BY feature
), weighted AS (
  SELECT c.source_id, c.feature, (1 + LN(c.frequency)) * i.idf_score AS weight
  FROM counts c JOIN idf i USING (feature)
)
SELECT source_id, feature,
       weight / SQRT(SUM(weight * weight) OVER (PARTITION BY source_id)) AS unit_weight
FROM weighted;

-- Sparse cosine is the dot product of the normalized vectors.
CREATE OR REPLACE VIEW PRODUCT_PAIR_SIMILARITY AS
SELECT a.source_id AS stylehaus_id, b.source_id AS urbanthread_id,
       LEAST(1, SUM(a.unit_weight * b.unit_weight)) AS embedding_score
FROM PRODUCT_EMBEDDINGS a
JOIN PRODUCT_EMBEDDINGS b ON a.feature = b.feature
WHERE STARTSWITH(a.source_id, 'StyleHaus:') AND STARTSWITH(b.source_id, 'UrbanThread:')
GROUP BY a.source_id, b.source_id;

CREATE OR REPLACE TABLE PRODUCT_MATCHES AS
WITH signals AS (
  SELECT s.source_id AS stylehaus_id, u.source_id AS urbanthread_id,
         s.product_name AS stylehaus_name, u.product_name AS urbanthread_name,
         s.size AS stylehaus_size, u.size AS urbanthread_size,
         s.color AS stylehaus_color, u.color AS urbanthread_color,
         s.brand_key <> '' AND s.brand_key = u.brand_key AS brand_agrees,
         COALESCE(s.size_key = u.size_key, FALSE) AS size_agrees,
         COALESCE(s.size_key <> u.size_key, FALSE) AS size_conflict,
         COALESCE(s.color_key = u.color_key, FALSE) AS color_agrees,
         COALESCE(s.color_key <> u.color_key, FALSE) AS color_conflict,
         COALESCE(v.embedding_score, 0) AS embedding_score,
         JAROWINKLER_SIMILARITY(s.name_token, u.name_token) / 100.0 AS name_score
  FROM STANDARDIZED_PRODUCTS s
  CROSS JOIN STANDARDIZED_PRODUCTS u
  LEFT JOIN PRODUCT_PAIR_SIMILARITY v
    ON s.source_id = v.stylehaus_id AND u.source_id = v.urbanthread_id
  WHERE s.source_catalog = 'StyleHaus' AND u.source_catalog = 'UrbanThread'
), scored AS (
  SELECT *,
         0.25 * embedding_score + 0.40 * name_score
           + IFF(brand_agrees, 0.13, 0) + IFF(size_agrees, 0.10, 0)
           + IFF(color_agrees, 0.07, 0) AS match_score
  FROM signals
), eligible AS (
  SELECT *, brand_agrees AND size_agrees AND NOT color_conflict
             AND name_score >= 0.64 AS eligible_for_merge
  FROM scored
), ranked AS (
  SELECT *,
         ROW_NUMBER() OVER (PARTITION BY stylehaus_id
           ORDER BY eligible_for_merge DESC, match_score DESC, urbanthread_id) AS stylehaus_rank,
         ROW_NUMBER() OVER (PARTITION BY urbanthread_id
           ORDER BY eligible_for_merge DESC, match_score DESC, stylehaus_id) AS urbanthread_rank,
         LEAD(IFF(eligible_for_merge, match_score, NULL)) OVER (PARTITION BY stylehaus_id
           ORDER BY eligible_for_merge DESC, match_score DESC, urbanthread_id) AS next_stylehaus_score,
         LEAD(IFF(eligible_for_merge, match_score, NULL)) OVER (PARTITION BY urbanthread_id
           ORDER BY eligible_for_merge DESC, match_score DESC, stylehaus_id) AS next_urbanthread_score
  FROM eligible
), decisions AS (
  SELECT *,
         CASE
           WHEN NOT brand_agrees THEN 'Different manufacturer'
           WHEN size_conflict THEN 'Conflicting sizes'
           WHEN match_score < 0.50 THEN 'Score below review threshold'
           WHEN color_conflict THEN 'Color differs; review variant or alias'
           WHEN NOT eligible_for_merge THEN 'Insufficient name or size agreement'
           WHEN match_score <= 0.85 THEN 'Score in review range'
           WHEN stylehaus_rank <> 1 OR urbanthread_rank <> 1
             OR match_score - COALESCE(next_stylehaus_score, 0) < 0.025
             OR match_score - COALESCE(next_urbanthread_score, 0) < 0.025
             THEN 'Competing candidate; review before merging'
           ELSE 'Mutual best match; brand and size agree with strong combined evidence'
         END AS decision_reason
  FROM ranked
)
SELECT *,
       CASE
         WHEN NOT brand_agrees OR size_conflict OR match_score < 0.50 THEN 'NO_MATCH'
         WHEN decision_reason LIKE 'Mutual best match%' THEN 'MATCH'
         ELSE 'POTENTIAL_MATCH'
       END AS decision
FROM decisions;
