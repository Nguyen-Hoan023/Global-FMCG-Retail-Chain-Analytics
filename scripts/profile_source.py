"""Profile the read-only FMCG source and record its schema in local SQL Server."""

from __future__ import annotations

import argparse
import csv
import hashlib
import json
import os
import re
import sys
from datetime import datetime, timezone
from pathlib import Path
from typing import Any
from uuid import uuid4

try:
    import pyodbc
except ImportError:
    pyodbc = None

try:
    from dotenv import load_dotenv
except ImportError:
    load_dotenv = None


PROJECT_ROOT = Path(__file__).resolve().parents[1]
EXPECTED_SOURCE_DATABASE = "xomdata_dataset"
EXPECTED_SOURCE_SCHEMA = "fmcg_sales"
DESTINATION_DRIVER = "ODBC Driver 18 for SQL Server"
TABLES = (
    "categories",
    "cities",
    "countries",
    "customers",
    "employees",
    "products",
    "sales",
)
CONNECT_TIMEOUT_SECONDS = 15
QUERY_TIMEOUT_SECONDS = 30

SOURCE_HEALTH_SQL = """
SELECT
    DB_NAME() AS database_name,
    CONVERT(nvarchar(128), DATABASEPROPERTYEX(DB_NAME(), 'Collation')) AS database_collation;
"""

DESTINATION_HEALTH_SQL = """
SELECT
    DB_NAME() AS database_name,
    CONVERT(nvarchar(128), DATABASEPROPERTYEX(DB_NAME(), 'Collation')) AS database_collation;
"""

CATALOG_SQL = """
SELECT
    TABLE_SCHEMA,
    TABLE_NAME,
    COLUMN_NAME,
    ORDINAL_POSITION,
    DATA_TYPE,
    IS_NULLABLE,
    CHARACTER_MAXIMUM_LENGTH,
    NUMERIC_PRECISION,
    NUMERIC_SCALE,
    DATETIME_PRECISION
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = ?
  AND TABLE_NAME IN (?, ?, ?, ?, ?, ?, ?)
ORDER BY TABLE_SCHEMA, TABLE_NAME, ORDINAL_POSITION;
"""

CONSTRAINT_SQL = """
SELECT
    tc.CONSTRAINT_TYPE,
    tc.CONSTRAINT_NAME,
    kcu.TABLE_SCHEMA,
    kcu.TABLE_NAME,
    kcu.COLUMN_NAME,
    kcu.ORDINAL_POSITION
FROM INFORMATION_SCHEMA.TABLE_CONSTRAINTS AS tc
JOIN INFORMATION_SCHEMA.KEY_COLUMN_USAGE AS kcu
  ON tc.CONSTRAINT_CATALOG = kcu.CONSTRAINT_CATALOG
 AND tc.CONSTRAINT_SCHEMA = kcu.CONSTRAINT_SCHEMA
 AND tc.CONSTRAINT_NAME = kcu.CONSTRAINT_NAME
 AND tc.TABLE_SCHEMA = kcu.TABLE_SCHEMA
 AND tc.TABLE_NAME = kcu.TABLE_NAME
WHERE tc.TABLE_SCHEMA = ?
  AND tc.TABLE_NAME IN (?, ?, ?, ?, ?, ?, ?)
  AND tc.CONSTRAINT_TYPE IN ('PRIMARY KEY', 'FOREIGN KEY', 'UNIQUE')
ORDER BY tc.CONSTRAINT_TYPE, tc.CONSTRAINT_NAME, kcu.ORDINAL_POSITION;
"""


class ProfileError(RuntimeError):
    """Raised when profiling cannot produce a safe schema contract."""


def utc_now() -> datetime:
    return datetime.now(timezone.utc)


def validate_connection_value(value: str, label: str) -> str:
    if not value.strip() or ";" in value or "}" in value or "\x00" in value:
        raise ProfileError(f"{label} contains unsupported characters.")
    return value


def quote_odbc_value(value: str) -> str:
    return "{" + value.replace("}", "}}") + "}"


def validate_snapshot_id(value: str) -> str:
    if not re.fullmatch(r"[A-Za-z0-9_-]+", value):
        raise ProfileError("Snapshot ID contains unsupported characters.")
    return value


def load_configuration(require_destination: bool) -> dict[str, str]:
    if load_dotenv is not None:
        load_dotenv(PROJECT_ROOT / ".env", override=False)

    required = ["SRC_HOST", "SRC_PORT", "SRC_DB", "SRC_USER", "SRC_PWD", "SRC_DRIVER"]
    if require_destination:
        required.extend(["DST_HOST", "DST_DB"])

    missing = [name for name in required if not os.getenv(name)]
    if missing:
        raise ProfileError("Missing required environment variables: " + ", ".join(missing))

    config = {name: os.environ[name] for name in required}
    try:
        port = int(config["SRC_PORT"])
    except ValueError as exc:
        raise ProfileError("SRC_PORT must be an integer.") from exc
    if not 1 <= port <= 65535:
        raise ProfileError("SRC_PORT must be between 1 and 65535.")

    for key in ("SRC_HOST", "SRC_DB", "SRC_USER", "SRC_DRIVER"):
        validate_connection_value(config[key], key)
    if require_destination:
        for key in ("DST_HOST", "DST_DB"):
            validate_connection_value(config[key], key)
    return config


def source_connection_string(config: dict[str, str]) -> str:
    return (
        f"DRIVER={{{config['SRC_DRIVER']}}};"
        f"SERVER={config['SRC_HOST']},{config['SRC_PORT']};"
        f"DATABASE={config['SRC_DB']};"
        f"UID={config['SRC_USER']};"
        f"PWD={quote_odbc_value(config['SRC_PWD'])};"
        "Encrypt=yes;"
        "TrustServerCertificate=yes;"
        f"Connection Timeout={CONNECT_TIMEOUT_SECONDS};"
        "Application Name=FMCG_Source_Profile;"
    )


def destination_connection_string(config: dict[str, str]) -> str:
    return (
        f"DRIVER={{{DESTINATION_DRIVER}}};"
        f"SERVER={config['DST_HOST']};"
        f"DATABASE={config['DST_DB']};"
        "Trusted_Connection=yes;"
        "Encrypt=yes;"
        "TrustServerCertificate=yes;"
        f"Connection Timeout={CONNECT_TIMEOUT_SECONDS};"
        "Application Name=FMCG_Local_Profile;"
    )


def connect(connection_string: str, label: str) -> Any:
    if pyodbc is None:
        raise ProfileError("pyodbc is not installed. Install project requirements first.")
    try:
        connection = pyodbc.connect(
            connection_string,
            timeout=CONNECT_TIMEOUT_SECONDS,
            autocommit=True,
        )
        connection.timeout = QUERY_TIMEOUT_SECONDS
        return connection
    except Exception as exc:
        raise ProfileError(f"{label} connection failed ({type(exc).__name__}).") from None


def rows_as_dicts(cursor: Any) -> list[dict[str, Any]]:
    names = [column[0].lower() for column in cursor.description]
    return [dict(zip(names, row)) for row in cursor.fetchall()]


def run_source_select(
    connection: Any,
    statement: str,
    parameters: tuple[Any, ...] = (),
) -> list[dict[str, Any]]:
    if statement not in (SOURCE_HEALTH_SQL, CATALOG_SQL, CONSTRAINT_SQL):
        raise ProfileError("Refusing to execute SQL outside the source query allowlist.")
    cursor = connection.cursor()
    cursor.execute(statement, *parameters)
    return rows_as_dicts(cursor)


def run_destination_select(connection: Any) -> list[dict[str, Any]]:
    cursor = connection.cursor()
    cursor.execute(DESTINATION_HEALTH_SQL)
    return rows_as_dicts(cursor)


def canonical_catalog(catalog: list[dict[str, Any]]) -> bytes:
    normalized = sorted(
        catalog,
        key=lambda row: (
            row["table_schema"],
            row["table_name"],
            row["ordinal_position"],
        ),
    )
    content = json.dumps(normalized, ensure_ascii=False, sort_keys=True, separators=(",", ":"))
    return content.encode("utf-8")


def write_csv_atomic(path: Path, rows: list[dict[str, Any]]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temp_path = path.with_suffix(path.suffix + ".partial")
    fields = list(rows[0].keys()) if rows else []
    with temp_path.open("w", encoding="utf-8-sig", newline="") as output:
        writer = csv.DictWriter(output, fieldnames=fields, extrasaction="raise")
        if fields:
            writer.writeheader()
            writer.writerows(rows)
    temp_path.replace(path)


def write_json_atomic(path: Path, payload: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    temp_path = path.with_suffix(path.suffix + ".partial")
    temp_path.write_text(
        json.dumps(payload, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
        encoding="utf-8",
    )
    temp_path.replace(path)


def read_source_catalog(
    config: dict[str, str],
) -> tuple[dict[str, Any], list[dict[str, Any]], list[dict[str, Any]]]:
    connection = connect(source_connection_string(config), "Source SQL Server")
    try:
        health = run_source_select(connection, SOURCE_HEALTH_SQL)
        if len(health) != 1 or health[0]["database_name"] != EXPECTED_SOURCE_DATABASE:
            raise ProfileError("Connected source database does not match the expected database.")

        catalog = run_source_select(
            connection,
            CATALOG_SQL,
            (EXPECTED_SOURCE_SCHEMA, *TABLES),
        )
        found_tables = {row["table_name"] for row in catalog}
        missing_tables = sorted(set(TABLES) - found_tables)
        if missing_tables:
            raise ProfileError(
                "The source catalog is incomplete. Missing or inaccessible tables: "
                + ", ".join(missing_tables)
            )

        constraints = run_source_select(
            connection,
            CONSTRAINT_SQL,
            (EXPECTED_SOURCE_SCHEMA, *TABLES),
        )
        return health[0], catalog, constraints
    finally:
        connection.close()


def write_profile_artifacts(
    snapshot_id: str,
    metadata: dict[str, Any],
    catalog: list[dict[str, Any]],
) -> None:
    metadata_dir = PROJECT_ROOT / "data" / "raw" / snapshot_id / "_metadata"
    docs_dir = PROJECT_ROOT / "docs" / "source_schema"
    write_csv_atomic(metadata_dir / "source_columns.csv", catalog)
    write_json_atomic(metadata_dir / "source_profile.json", metadata)
    write_csv_atomic(docs_dir / f"{snapshot_id}.csv", catalog)
    write_json_atomic(docs_dir / f"{snapshot_id}.json", metadata)


def verify_destination(
    connection: Any,
    config: dict[str, str],
    source_collation: str | None,
) -> None:
    health = run_destination_select(connection)
    if len(health) != 1 or health[0]["database_name"] != config["DST_DB"]:
        raise ProfileError("Connected local database does not match DST_DB.")

    destination_collation = health[0]["database_collation"]
    if source_collation and destination_collation != source_collation:
        raise ProfileError(
            "Local database collation does not match the source catalog. "
            "Set the source collation in sql/00_schemas.sql and create a matching local database."
        )


def persist_profile_locally(
    config: dict[str, str],
    snapshot_id: str,
    metadata: dict[str, Any],
    catalog: list[dict[str, Any]],
    constraints: list[dict[str, Any]],
) -> str:
    connection = connect(destination_connection_string(config), "Local SQL Server")
    profile_run_id = str(uuid4())
    try:
        verify_destination(connection, config, metadata["source_database_collation"])
        cursor = connection.cursor()
        cursor.execute(
            """
            INSERT INTO audit.profile_run (
                profile_run_id, snapshot_id, started_at_utc, completed_at_utc,
                status, source_database, source_schema, source_database_collation,
                source_schema_hash, output_metadata_path, failure_summary
            )
            VALUES (?, ?, SYSUTCDATETIME(), NULL, 'started', ?, ?, ?, ?, ?, NULL);
            """,
            profile_run_id,
            snapshot_id,
            metadata["source_database"],
            metadata["source_schema"],
            metadata["source_database_collation"],
            metadata["source_schema_hash"],
            metadata["output_metadata_path"],
        )

        catalog_values = [
            (
                profile_run_id,
                row["table_schema"],
                row["table_name"],
                row["column_name"],
                row["ordinal_position"],
                row["data_type"],
                row["is_nullable"],
                row["character_maximum_length"],
                row["numeric_precision"],
                row["numeric_scale"],
                row["datetime_precision"],
            )
            for row in catalog
        ]
        cursor.fast_executemany = True
        cursor.executemany(
            """
            INSERT INTO audit.source_schema_catalog (
                profile_run_id, table_schema, table_name, column_name,
                ordinal_position, data_type, is_nullable,
                character_maximum_length, numeric_precision, numeric_scale,
                datetime_precision
            )
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """,
            catalog_values,
        )

        if constraints:
            constraint_values = [
                (
                    profile_run_id,
                    row["constraint_type"],
                    row["constraint_name"],
                    row["table_schema"],
                    row["table_name"],
                    row["column_name"],
                    row["ordinal_position"],
                )
                for row in constraints
            ]
            cursor.executemany(
                """
                INSERT INTO audit.source_constraint_catalog (
                    profile_run_id, constraint_type, constraint_name,
                    table_schema, table_name, column_name, ordinal_position
                )
                VALUES (?, ?, ?, ?, ?, ?, ?);
                """,
                constraint_values,
            )

        cursor.execute(
            """
            UPDATE audit.profile_run
            SET status = 'succeeded', completed_at_utc = SYSUTCDATETIME()
            WHERE profile_run_id = ?;
            """,
            profile_run_id,
        )
        return profile_run_id
    except ProfileError:
        raise
    except Exception as exc:
        try:
            cursor = connection.cursor()
            cursor.execute(
                """
                UPDATE audit.profile_run
                SET status = 'failed',
                    completed_at_utc = SYSUTCDATETIME(),
                    failure_summary = ?
                WHERE profile_run_id = ?;
                """,
                f"Local profile persistence failed ({type(exc).__name__}).",
                profile_run_id,
            )
        except Exception:
            pass
        raise ProfileError(
            f"Local profile persistence failed ({type(exc).__name__})."
        ) from None
    finally:
        connection.close()


def make_snapshot_id() -> str:
    return "fmcg_sales_" + utc_now().strftime("%Y%m%dT%H%M%SZ")


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Profile source metadata and record the schema contract in local SQL Server."
    )
    parser.add_argument(
        "--snapshot-id",
        help="Optional snapshot ID. If omitted, a UTC timestamp ID is generated.",
    )
    parser.add_argument(
        "--phase",
        choices=("A",),
        help="Run phase A only: connect to source, capture its collation, and write the schema catalog.",
    )
    parser.add_argument(
        "--catalog-only",
        action="store_true",
        help="Alias for --phase A.",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    if args.phase == "A" and args.catalog_only:
        print("Choose either --phase A or --catalog-only, not both.", file=sys.stderr)
        return 2
    catalog_only = args.phase == "A" or args.catalog_only
    snapshot_id = validate_snapshot_id(args.snapshot_id) if args.snapshot_id else make_snapshot_id()

    try:
        config = load_configuration(require_destination=not catalog_only)
        if config["SRC_DB"] != EXPECTED_SOURCE_DATABASE:
            raise ProfileError(
                f"SRC_DB must be {EXPECTED_SOURCE_DATABASE} for this project."
            )

        health, catalog, constraints = read_source_catalog(config)
        schema_hash = hashlib.sha256(canonical_catalog(catalog)).hexdigest()
        metadata = {
            "snapshot_id": snapshot_id,
            "created_at_utc": utc_now().isoformat(),
            "source_database": EXPECTED_SOURCE_DATABASE,
            "source_schema": EXPECTED_SOURCE_SCHEMA,
            "source_database_collation": health["database_collation"],
            "source_schema_hash": schema_hash,
            "tables": list(TABLES),
            "column_count": len(catalog),
            "constraint_count": len(constraints),
            "constraints": constraints,
            "profile_phase": "A" if catalog_only else "A-B",
            "data_rows_read": 0,
            "output_metadata_path": f"data/raw/{snapshot_id}/_metadata",
        }
        write_profile_artifacts(snapshot_id, metadata, catalog)

        profile_run_id = None
        if not catalog_only:
            profile_run_id = persist_profile_locally(
                config,
                snapshot_id,
                metadata,
                catalog,
                constraints,
            )
    except ProfileError as exc:
        print(f"PROFILE FAILED: {exc}", file=sys.stderr)
        return 1

    completed_phase = "A" if catalog_only else "A-B"
    print(f"Profile phase {completed_phase} succeeded for snapshot {snapshot_id}.")
    print(f"Catalog columns: {len(catalog)}")
    print(f"Declared constraints: {len(constraints)}")
    print(f"Source collation: {health['database_collation']}")
    print(f"Schema SHA-256: {schema_hash}")
    print("No source data rows were read.")
    print(f"Catalog: data/raw/{snapshot_id}/_metadata/source_columns.csv")
    print(f"Review copy: docs/source_schema/{snapshot_id}.csv")
    if catalog_only:
        print("Phase A completed. Create the local database with sql/00_schemas.sql next.")
    else:
        print(f"Local audit profile run: {profile_run_id}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
