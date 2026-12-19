# Design notes

The retailer catalog is resolved at the sellable variant level. A Nike Air Max 90 size 10 and size 11 are different products even when the name and description are nearly identical. Source data is kept in separate raw tables, then mapped into one schema with source-specific IDs, typed prices and timestamps, and normalized model text, brands, colors, and sizes. Normalization is used for comparison and the gold catalog preserves the selected source wording.

## Matching

The assignment trial returned an explicit restriction for the tested 768- and 1,024-dimensional Cortex models. The runnable pipeline learns a sparse TF-IDF embedding from normalized title character trigrams entirely in Snowflake. It computes cosine similarity by joining sparse feature weights. Trigrams help when titles differ in punctuation or word order, while separate size and color signals protect sellable variants. A feature embedding cannot infer semantically equivalent wording with little shared text. The optional Cortex implementation takes normalized title, brand, and description as input. Neither path relies on an LLM prompt.

The score is 25% embedding cosine similarity, 40% normalized title similarity, 13% brand agreement, 10% size agreement, and 7% color agreement. Scores above 0.85 may auto-merge when both sides select each other, key fields agree, and the next candidate is at least 0.025 behind. Scores from 0.50 through 0.85 are generally review candidates. Brand or size conflicts reject a pair. Color conflicts and ambiguous alternatives go to review. Scores below 0.50 are rejected. The interviewer's bands set the starting thresholds. The score is a ranking heuristic and would need labeled examples and broader validation before it could be interpreted as a probability.

## Surviving fields and lineage

Each confirmed pair or singleton has one master. The latest source timestamp wins, with source ID breaking ties. Merged field values are selected independently. The longer available name and description win, the lowest available price wins, and the latest available record wins for other fields. Ties use a deterministic source order after recency. Each selected field stores its source catalog and SKU. A match can have an UrbanThread master and still carry StyleHaus pricing. Potential matches stay unmerged and are inspectable with the original evidence.

## Trade-offs and scale

All cross-catalog pairs are evaluated because this dataset is small. Larger runs would block by normalized manufacturer and product family, add a second candidate-generation route to recover records missed by the first block, retrieve a bounded number of neighbors for each product, and rescore only those candidates. Embeddings should be cached by normalized input and recomputed for changed rows. A production deployment would maintain persistent product IDs across arrivals and membership changes, save reviewed pairs, measure precision and recall across product families, and track per-run costs and review workload. For this snapshot, product IDs are reproducible for identical inputs. The conservative one-to-one matching policy leaves ambiguous cases for review and can miss genuine overlaps.

## Observed Snowflake run

The two supplied files loaded 94 StyleHaus and 70 UrbanThread records. The SQL run returned 19 confirmed pairs, 46 potential pairs for review, and 145 gold products. Every product group had exactly one master. The Nike Air Max 90 size-10 pair scored 0.950. The price was 129.99 from StyleHaus, and UrbanThread UT-1001 was the master. The size-10 versus size-11 example was rejected for conflicting sizes. The brief estimates roughly 30 overlapping products. The observed confirmed count is lower because automatic merging is conservative and the potential queue remains unresolved. The inputs do not provide labeled ground truth.
