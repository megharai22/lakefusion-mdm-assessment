USE SCHEMA LAKEFUSION_MDM.CATALOG;

SELECT 'StyleHaus' AS dataset, COUNT(*) AS row_count FROM RAW_STYLEHAUS
UNION ALL SELECT 'UrbanThread', COUNT(*) FROM RAW_URBANTHREAD;

SELECT decision, COUNT(*) AS pair_count FROM PRODUCT_MATCHES GROUP BY decision ORDER BY decision;

SELECT stylehaus_id, urbanthread_id, stylehaus_size, urbanthread_size,
       ROUND(match_score, 3) AS match_score, decision, decision_reason
FROM PRODUCT_MATCHES
WHERE stylehaus_id IN ('StyleHaus:SH-NK-AM90-WHT-10', 'StyleHaus:SH-NK-AM90-WHT-11')
  AND urbanthread_id IN ('UrbanThread:UT-1001', 'UrbanThread:UT-1002')
ORDER BY stylehaus_id, urbanthread_id;

SELECT g.product_id, g.product_name, g.price, g.master_source_id,
       g.field_lineage:price AS price_lineage, g.source_records
FROM GOLD_PRODUCTS g JOIN PRODUCT_MEMBERSHIP m USING (product_id)
WHERE m.source_id = 'StyleHaus:SH-NK-AM90-WHT-10';

SELECT (SELECT COUNT(*) FROM STANDARDIZED_PRODUCTS) AS source_rows,
       (SELECT COUNT(*) FROM PRODUCT_MEMBERSHIP) AS membership_rows,
       (SELECT COUNT(DISTINCT source_id) FROM PRODUCT_MEMBERSHIP) AS unique_members,
       (SELECT COUNT(*) FROM GOLD_PRODUCTS) AS gold_rows,
       (SELECT COUNT_IF(decision = 'MATCH') FROM PRODUCT_MATCHES) AS confirmed_pairs;

SELECT product_id, COUNT_IF(record_role = 'MASTER') AS master_count
FROM PRODUCT_MEMBERSHIP GROUP BY product_id HAVING master_count <> 1;
