"""Read-only FastAPI service for the merged product catalog."""

import json
from contextlib import closing

from fastapi import FastAPI, HTTPException, Query
from snowflake.connector import DictCursor
from snowflake.connector.errors import Error as SnowflakeError

from pipeline import connect

app = FastAPI(title="LakeFusion Product Catalog")
GOLD = "LAKEFUSION_MDM.CATALOG.GOLD_PRODUCTS"

SEARCH_SQL = f"""
WITH terms AS (SELECT LOWER(TRIM(%s)) AS query),
ranked AS (
    SELECT product_id, product_name, brand, price,
           CASE
             WHEN LOWER(product_name) = terms.query THEN 100
             WHEN POSITION(terms.query, LOWER(product_name)) > 0 THEN 95
             ELSE JAROWINKLER_SIMILARITY(LOWER(product_name), terms.query)
           END AS relevance
    FROM {GOLD} CROSS JOIN terms
)
SELECT * FROM ranked
WHERE relevance >= 65
ORDER BY relevance DESC, product_name, product_id
LIMIT %s
"""


def query(sql, params):
    try:
        with connect() as conn, closing(conn.cursor(DictCursor)) as cursor:
            cursor.execute(sql, params)
            return [{name.lower(): value for name, value in row.items()} for row in cursor]
    except SnowflakeError as exc:
        raise HTTPException(
            status_code=503, detail="The catalog is temporarily unavailable."
        ) from exc


@app.get("/products/search")
def search_products(q: str = Query(min_length=2, max_length=100),
                    limit: int = Query(default=10, ge=1, le=50)):
    if len(q.strip()) < 2:
        raise HTTPException(status_code=422, detail="Enter at least two non-space characters.")
    return {"results": query(SEARCH_SQL, (q.strip(), limit))}


@app.get("/products/{product_id}")
def get_product(product_id: str):
    rows = query(f"SELECT * FROM {GOLD} WHERE product_id = %s", (product_id,))
    if not rows:
        raise HTTPException(status_code=404, detail="Product not found.")
    product = rows[0]
    for field in ("field_lineage", "source_records"):
        if isinstance(product[field], str):
            product[field] = json.loads(product[field])
    return product
