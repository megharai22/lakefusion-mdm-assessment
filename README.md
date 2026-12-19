# E-commerce product catalog consolidation

Snowflake pipeline for the StyleHaus and UrbanThread catalogs, plus a FastAPI service that reads the gold table.

## Run

1. Put the two original CSVs from the assessment in `datasets/`, or pass their folder with `--data-dir`.
2. Configure an existing Snowflake Python connector connection profile and set `SNOWFLAKE_CONNECTION_NAME` to its name, or use the connector's default profile. The profile needs a warehouse, project database creation permissions (or write access to an existing `LAKEFUSION_MDM.CATALOG`), and usage on its warehouse. The default pipeline trains sparse TF-IDF embeddings in Snowflake SQL and does not require Cortex. Use the account's supported authentication method and keep credentials outside the repository.
3. Install dependencies, build the catalog, and start the API from the repo root.

```bash
python -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
python pipeline.py --data-dir datasets
uvicorn api:app --host 127.0.0.1 --port 8000
```

Open http://127.0.0.1:8000/docs or request `GET /products/search?q=Nike+Air+Max+90`. Copy a returned product ID into `GET /products/{product_id}` to see the product, master and child source records, match rationale, and per-field lineage. For a deployment, use a separate Snowflake profile with SELECT access to the gold table for the API.

## Tables and validation

| Snowflake object | What it contains |
|---|---|
| `RAW_STYLEHAUS`, `RAW_URBANTHREAD` | Source snapshots |
| `STANDARDIZED_PRODUCTS` | Mapped fields and normalized comparison keys |
| `PRODUCT_EMBEDDINGS` | Sparse TF-IDF embedding features |
| `PRODUCT_MATCHES` | Every cross-catalog pair, signal scores and decision |
| `POTENTIAL_PRODUCT_MATCHES` | Pairs to review |
| `PRODUCT_MEMBERSHIP` | Exactly one membership per source row |
| `GOLD_PRODUCTS` | One row per resolved product, including lineage |

`sql/04_verify.sql` prints counts, the Nike Air Max 90 examples, the gold price lineage, and any group with an invalid master count. Verify 94 StyleHaus and 70 UrbanThread input rows, 6,580 candidate pairs, and 164 distinct members. The gold count should equal 164 minus the number of confirmed pairs. Run one pipeline refresh at a time. The raw inputs refresh in one transaction, gold is replaced by a single statement, and re-running the pipeline with the same files recreates the analysis.

## Optional Cortex embeddings

The trial rejected AI_EMBED for both tested model dimensions and blocks legacy Cortex embedding functions. The runnable pipeline uses character trigram TF-IDF embeddings fitted to the catalog in Snowflake. On a Cortex-enabled account, `sql/cortex_embeddings_optional.sql` supplies an alternative similarity view. Use it in place of the TF-IDF setup portion of `02_match.sql` and reassess thresholds before merging.

Use `sql/05_demo.sql` for the check-in. It shows the catalog counts, compares the two Nike candidates, and displays the confirmed price and source lineage.
