"""Run the catalog pipeline against the supplied pair of CSVs."""

import argparse
import csv
import os
from pathlib import Path

import snowflake.connector

ROOT = Path(__file__).parent
SOURCES = {
    "stylehaus_products.csv": (
        "RAW_STYLEHAUS",
        "sku product_name brand category description price color size material in_stock updated_at",
    ),
    "urbanthread_products.csv": (
        "RAW_URBANTHREAD",
        "product_code title manufacturer type details retail_price colour dimensions fabric availability last_modified",
    ),
}


def connect():
    """Read a named Snowflake connection or use the configured default."""
    name = os.getenv("SNOWFLAKE_CONNECTION_NAME")
    return snowflake.connector.connect(**({"connection_name": name} if name else {}))


def read_catalog(path, columns):
    with path.open(encoding="utf-8-sig", newline="") as handle:
        reader = csv.DictReader(handle)
        if reader.fieldnames != columns:
            raise ValueError(f"Unexpected columns in {path.name}: {reader.fieldnames}")
        rows = []
        ids = set()
        for line, row in enumerate(reader, start=2):
            sku = row[columns[0]]
            if None in row or None in row.values() or not sku or sku in ids:
                raise ValueError(f"Malformed row or duplicate source ID in {path.name}:{line}")
            ids.add(sku)
            rows.append(tuple(row[name] or None for name in columns))
        return rows


def execute_file(conn, path, display=False):
    with path.open(encoding="utf-8") as handle:
        for cursor in conn.execute_stream(handle):
            try:
                if display and cursor.description:
                    print([column.name for column in cursor.description])
                    for row in cursor:
                        print(row)
            finally:
                cursor.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--data-dir", type=Path, default=ROOT / "datasets")
    args = parser.parse_args()
    catalogs = [
        (table, fields.split(), read_catalog(args.data_dir / filename, fields.split()))
        for filename, (table, fields) in SOURCES.items()
    ]
    with connect() as conn:
        execute_file(conn, ROOT / "sql/00_setup.sql")
        with conn.cursor() as cursor:
            cursor.execute("BEGIN")
            try:
                for table, columns, rows in catalogs:
                    # Table and column identifiers come from the fixed source schemas above.
                    cursor.execute(f"DELETE FROM {table}")
                    if rows:
                        binds = ", ".join(["%s"] * len(columns))
                        cursor.executemany(
                            f"INSERT INTO {table} ({', '.join(columns)}) VALUES ({binds})",
                            rows,
                        )
                    print(f"{table}: {len(rows)} source rows")
                conn.commit()
            except Exception:
                conn.rollback()
                raise
        for number, step in enumerate(
            ("standardize", "match", "gold", "verify"), start=1
        ):
            execute_file(conn, ROOT / f"sql/{number:02}_{step}.sql", display=step == "verify")


if __name__ == "__main__":
    main()
