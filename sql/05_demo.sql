USE SCHEMA LAKEFUSION_MDM.CATALOG;

SELECT
    (SELECT COUNT(*) FROM RAW_STYLEHAUS) AS stylehaus_rows,
    (SELECT COUNT(*) FROM RAW_URBANTHREAD) AS urbanthread_rows,
    (SELECT COUNT_IF(decision = 'MATCH') FROM PRODUCT_MATCHES) AS confirmed_pairs,
    (SELECT COUNT_IF(decision = 'POTENTIAL_MATCH') FROM PRODUCT_MATCHES) AS potential_pairs,
    (SELECT COUNT(*) FROM GOLD_PRODUCTS) AS gold_rows;

SELECT stylehaus_id, urbanthread_id, ROUND(match_score, 3) AS match_score,
       decision, decision_reason
FROM PRODUCT_MATCHES
WHERE stylehaus_id = 'StyleHaus:SH-NK-AM90-WHT-10'
  AND urbanthread_id IN ('UrbanThread:UT-1001', 'UrbanThread:UT-1002')
ORDER BY urbanthread_id;

SELECT g.product_id, g.price, g.field_lineage:price AS price_lineage,
       g.master_source_id, g.source_records
FROM GOLD_PRODUCTS g JOIN PRODUCT_MEMBERSHIP m USING (product_id)
WHERE m.source_id = 'StyleHaus:SH-NK-AM90-WHT-10';
