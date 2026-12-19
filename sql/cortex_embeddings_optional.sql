-- Optional alternative for an account with a supported Cortex embedding model.
-- Replace the PRODUCT_EMBEDDINGS and PRODUCT_PAIR_SIMILARITY definitions in
-- 02_match.sql with this section to test the alternative and recalibrate scores.
USE SCHEMA LAKEFUSION_MDM.CATALOG;

CREATE OR REPLACE TABLE CORTEX_PRODUCT_EMBEDDINGS AS
SELECT source_id, source_catalog,
       AI_EMBED('snowflake-arctic-embed-l-v2.0',
        CONCAT_WS(' ', name_token, brand_key, COALESCE(description, ''))) AS embedding
FROM STANDARDIZED_PRODUCTS;

CREATE OR REPLACE VIEW PRODUCT_PAIR_SIMILARITY AS
SELECT a.source_id AS stylehaus_id, b.source_id AS urbanthread_id,
       GREATEST(0, LEAST(1, VECTOR_COSINE_SIMILARITY(a.embedding, b.embedding))) AS embedding_score
FROM CORTEX_PRODUCT_EMBEDDINGS a CROSS JOIN CORTEX_PRODUCT_EMBEDDINGS b
WHERE a.source_catalog = 'StyleHaus' AND b.source_catalog = 'UrbanThread';
