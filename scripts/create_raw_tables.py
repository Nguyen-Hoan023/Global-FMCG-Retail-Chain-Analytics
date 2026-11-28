"""Generate raw-table DDL from a captured SQL Server source catalog."""

from __future__ import annotations

import argparse
import csv
import json
import os
import re
import sys
import tempfile
from collections import defaultdict
from pathlib import Path
from typing import Any


PROJECT_ROOT = Path(__file__).resolve().parents[1]
EXPECTED_SCHEMA = "fmcg_sales"
EXPECTED_TABLES = (
    "categories",
    "cities",
    "countries",
    "customers",
    "employees",
    "products",
    "sales",
)


class DdlError(RuntimeError):
    pass


def quote_identifier(value: str) -> str:
    if not value or len(value) > 128 or any(ord(char) < 32 for char in value):
        raise DdlError(f"Invalid SQL Server identifier in source catalog: {value!r}")
    return "[" + value.replace("]", "]]" ) + "]"


def integer_field(row: dict[str, Any], name: str) -> int:
    value = row.get(name)
    if value in (None, ""):
        raise DdlError(f"Catalog field {name} is missing for {row.get('column_name')}.")
    try:
        return int(value)
    except (TypeError, ValueError) as exc:
        raise DdlError(f"Catalog field {name} is invalid for {row.get('column_name')}.") from exc


def render_type(row: dict[str, Any]) -> str:
    data_type = str(row.get("data_type", "")).lower()
    character_types = {"char", "varchar", "nchar", "nvarchar", "binary", "varbinary"}
    decimal_types = {"decimal", "numeric"}
    precision_types = {"datetime2", "datetimeoffset", "time"}
    simple_types = {
        "bigint", "bit", "date", "datetime", "image", "int", "money",
        "ntext", "real", "smalldatetime", "smallint", "smallmoney", "text",
        "tinyint", "uniqueidentifier", "xml",
    }

    if data_type in character_types:
        length = integer_field(row, "character_maximum_length")
        if length == -1:
            return f"{data_type}(max)"
        if length < 1:
            raise DdlError(f"Invalid length for {row.get('column_name')}.")
        return f"{data_type}({length})"
    if data_type in decimal_types:
        precision = integer_field(row, "numeric_precision")
        scale = integer_field(row, "numeric_scale")
        if not 1 <= precision <= 38 or not 0 <= scale <= precision:
            raise DdlError(f"Invalid decimal precision/scale for {row.get('column_name')}.")
        return f"{data_type}({precision},{scale})"
    if data_type in precision_types:
        precision = integer_field(row, "datetime_precision")
        if not 0 <= precision <= 7:
            raise DdlError(f"Invalid datetime precision for {row.get('column_name')}.")
        return f"{data_type}({precision})"
    if data_type == "float":
        precision = row.get("numeric_precision")
        return f"float({int(precision)})" if precision not in (None, "") else "float"
    if data_type in simple_types:
        return data_type
    raise DdlError(f"Unsupported source SQL type {data_type!r}.")


def load_snapshot(snapshot_id: str) -> tuple[list[dict[str, str]], dict[str, Any]]:
    if not re.fullmatch(r"[A-Za-z0-9_-]+", snapshot_id):
        raise DdlError("Snapshot ID may contain only letters, numbers, '_' and '-'.")
    metadata_dir = PROJECT_ROOT / "data" / "raw" / snapshot_id / "_metadata"
    columns_path = metadata_dir / "source_columns.csv"
    profile_path = metadata_dir / "source_profile.json"
    if not columns_path.is_file() or not profile_path.is_file():
        raise DdlError(f"Snapshot metadata is incomplete under {metadata_dir}.")
    with columns_path.open("r", encoding="utf-8-sig", newline="") as handle:
        columns = list(csv.DictReader(handle))
    profile = json.loads(profile_path.read_text(encoding="utf-8"))
    if profile.get("snapshot_id") != snapshot_id:
        raise DdlError("Snapshot ID in source_profile.json does not match the requested ID.")
    if profile.get("source_schema") != EXPECTED_SCHEMA:
        raise DdlError(f"Expected source schema {EXPECTED_SCHEMA!r}.")
    if set(profile.get("tables", [])) != set(EXPECTED_TABLES):
        raise DdlError("The profiled table list does not match the seven expected tables.")
    if len(columns) != profile.get("column_count"):
        raise DdlError("Catalog row count does not match source_profile.json.")
    if any(row.get("table_schema") != EXPECTED_SCHEMA for row in columns):
        raise DdlError("Catalog contains a table from an unexpected source schema.")
    return columns, profile


def render_sql(snapshot_id: str, columns: list[dict[str, str]], profile: dict[str, Any]) -> str:
    by_table: dict[str, list[dict[str, str]]] = defaultdict(list)
    for row in columns:
        table = row.get("table_name", "")
        if table not in EXPECTED_TABLES:
            raise DdlError(f"Unexpected source table {table!r}.")
        if row.get("is_nullable") not in {"YES", "NO"}:
            raise DdlError(f"Invalid nullability for {table}.{row.get('column_name')}.")
        by_table[table].append(row)

    if set(by_table) != set(EXPECTED_TABLES):
        raise DdlError("Catalog does not contain all seven expected tables.")

    primary_keys: dict[str, list[tuple[int, str]]] = defaultdict(list)
    for constraint in profile.get("constraints", []):
        if constraint.get("constraint_type") == "PRIMARY KEY":
            table = constraint.get("table_name")
            if table not in EXPECTED_TABLES:
                raise DdlError(f"Unexpected primary-key table {table!r}.")
            primary_keys[table].append(
                (int(constraint["ordinal_position"]), str(constraint["column_name"]))
            )

    for table in EXPECTED_TABLES:
        by_table[table].sort(key=lambda item: integer_field(item, "ordinal_position"))
        names = [row["column_name"] for row in by_table[table]]
        if len(names) != len(set(names)):
            raise DdlError(f"Duplicate catalog columns found in {table}.")
        if "_loaded_at" in names:
            raise DdlError(f"Source table {table} already contains reserved column _loaded_at.")
        if not primary_keys.get(table):
            raise DdlError(f"No source primary key found for {table}.")
        pk_columns = [name for _, name in sorted(primary_keys[table])]
        if any(name not in names for name in pk_columns):
            raise DdlError(f"Primary key for {table} references a column missing from catalog.")

    lines = [
        "/* Generated from the captured source catalog. Do not edit by hand.",
        f"   Snapshot: {snapshot_id}",
        f"   Source schema SHA-256: {profile.get('source_schema_hash', 'unknown')}",
        "   Raw payload columns preserve source names and SQL types; no foreign keys are added.",
        "*/",
        "USE [fmcg];",
        "GO",
        "SET NOCOUNT ON;",
        "SET XACT_ABORT ON;",
        "BEGIN TRANSACTION;",
        "IF SCHEMA_ID(N'raw') IS NULL THROW 51000, 'Schema raw does not exist. Run sql/00_schemas.sql first.', 1;",
    ]
    for table in EXPECTED_TABLES:
        lines.append(
            f"IF OBJECT_ID(N'raw.{table}', N'U') IS NOT NULL "
            f"THROW 51001, 'Table raw.{table} already exists; refusing to overwrite it.', 1;"
        )
    lines.append("")

    for table in EXPECTED_TABLES:
        definitions = []
        for row in by_table[table]:
            nullability = "NULL" if row["is_nullable"] == "YES" else "NOT NULL"
            definitions.append(
                f"    {quote_identifier(row['column_name'])} {render_type(row)} {nullability}"
            )
        definitions.append(
            "    [_loaded_at] datetime2(7) NOT NULL "
            f"CONSTRAINT {quote_identifier(f'DF_raw_{table}_loaded_at')} DEFAULT (SYSUTCDATETIME())"
        )
        pk_columns = [name for _, name in sorted(primary_keys[table])]
        pk_sql = ", ".join(quote_identifier(name) for name in pk_columns)
        definitions.append(
            f"    CONSTRAINT {quote_identifier(f'PK_raw_{table}')} PRIMARY KEY CLUSTERED ({pk_sql})"
        )
        lines.append(f"CREATE TABLE [raw].{quote_identifier(table)} (")
        lines.append(",\n".join(definitions))
        lines.append(");")
        lines.append("GO")

    # GO ends the SQL batch, so commit in a final batch after all CREATE TABLE statements.
    lines.extend(["COMMIT TRANSACTION;", "GO", ""])
    # Keep all DDL in one batch so a failure can roll back the transaction.
    return "\n".join(line for line in lines if line != "GO")


def write_atomic(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temp_name = None
    try:
        with tempfile.NamedTemporaryFile(
            "w", encoding="utf-8", newline="\n", dir=path.parent,
            prefix=f".{path.name}.", suffix=".tmp", delete=False,
        ) as handle:
            temp_name = handle.name
            handle.write(content)
            handle.flush()
            os.fsync(handle.fileno())
        os.replace(temp_name, path)
    finally:
        if temp_name and os.path.exists(temp_name):
            os.unlink(temp_name)


def main() -> int:
    parser = argparse.ArgumentParser(description="Generate raw table DDL from source profile metadata.")
    parser.add_argument("--snapshot-id", default="fmcg_initial")
    args = parser.parse_args()
    try:
        columns, profile = load_snapshot(args.snapshot_id)
        output_path = PROJECT_ROOT / "sql" / "01_raw.sql"
        write_atomic(output_path, render_sql(args.snapshot_id, columns, profile))
    except (DdlError, OSError, json.JSONDecodeError, KeyError, TypeError, ValueError) as exc:
        print(f"RAW DDL GENERATION FAILED: {exc}", file=sys.stderr)
        return 1
    print(f"Generated {output_path.relative_to(PROJECT_ROOT)} from snapshot {args.snapshot_id}.")
    print(f"Source columns: {len(columns)} across {len(EXPECTED_TABLES)} tables.")
    print("Raw payload types, nullability, and primary keys come from the captured source catalog.")
    print("No source rows were read and no database objects were changed.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
