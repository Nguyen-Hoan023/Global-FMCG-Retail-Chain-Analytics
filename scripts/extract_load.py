"""Copy the profiled FMCG snapshot from read-only SQL Server into local raw tables."""

from __future__ import annotations

import argparse
import csv
import json
import logging
import math
import os
import re
import socket
import sys
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Iterable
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
SNAPSHOT_ID = "fmcg_initial"
SOURCE_DATABASE = "xomdata_dataset"
SOURCE_SCHEMA = "fmcg_sales"
TARGET_DATABASE = "fmcg"
TARGET_SCHEMA = "raw"
TARGET_DRIVER = "ODBC Driver 18 for SQL Server"
TABLES = (
    "categories",
    "cities",
    "countries",
    "customers",
    "employees",
    "products",
    "sales",
)
SMALL_TABLES = tuple(table for table in TABLES if table != "sales")
CONNECT_TIMEOUT_SECONDS = 15
SOURCE_QUERY_TIMEOUT_SECONDS = 300
FETCH_ROWS = 10_000
INSERT_ROWS = 5_000
SOURCE_RETRY_DELAYS = (2, 10, 30)
CATALOG_FIELDS = (
    "table_schema",
    "table_name",
    "column_name",
    "ordinal_position",
    "data_type",
    "is_nullable",
    "character_maximum_length",
    "numeric_precision",
    "numeric_scale",
    "datetime_precision",
)
INTEGER_FIELDS = {
    "ordinal_position",
    "character_maximum_length",
    "numeric_precision",
    "numeric_scale",
    "datetime_precision",
}


class LoadError(RuntimeError):
    pass


class ExistingDataBlocked(LoadError):
    pass


def utc_now() -> datetime:
    return datetime.now(timezone.utc)


def quote_identifier(value: str) -> str:
    if not value or len(value) > 128 or any(ord(char) < 32 for char in value):
        raise LoadError(f"Invalid SQL identifier in saved catalog: {value!r}.")
    return "[" + value.replace("]", "]]") + "]"


def quote_odbc_value(value: str) -> str:
    return "{" + value.replace("}", "}}") + "}"


def is_local_host(host: str) -> bool:
    raw_host = host.strip().casefold()
    normalized = raw_host if raw_host in {".", "(local)"} else raw_host.rstrip(".")
    local_names = {
        ".",
        "(local)",
        "localhost",
        "127.0.0.1",
        "::1",
        socket.gethostname().casefold().rstrip("."),
        socket.getfqdn().casefold().rstrip("."),
    }
    return normalized in local_names


def load_config() -> dict[str, str]:
    if load_dotenv is None:
        raise LoadError("python-dotenv is missing. Install project requirements first.")
    load_dotenv(PROJECT_ROOT / ".env", override=False)

    required = ("SRC_HOST", "SRC_PORT", "SRC_DB", "SRC_USER", "SRC_PWD", "SRC_DRIVER", "DST_HOST", "DST_DB")
    missing = [name for name in required if not os.getenv(name, "").strip()]
    if missing:
        raise LoadError("Missing required .env values: " + ", ".join(missing))
    config = {name: os.environ[name].strip() for name in required}
    try:
        port = int(config["SRC_PORT"])
    except ValueError as exc:
        raise LoadError("SRC_PORT must be an integer.") from exc
    if not 1 <= port <= 65535:
        raise LoadError("SRC_PORT must be between 1 and 65535.")
    for name in ("SRC_HOST", "SRC_DB", "SRC_USER", "SRC_DRIVER", "DST_HOST", "DST_DB"):
        value = config[name]
        if ";" in value or "\x00" in value or "}" in value:
            raise LoadError(f"{name} contains unsupported connection-string characters.")
    if config["SRC_DB"].casefold() != SOURCE_DATABASE.casefold():
        raise LoadError(f"SRC_DB must be {SOURCE_DATABASE!r} for this project.")
    if config["DST_DB"].casefold() != TARGET_DATABASE.casefold():
        raise LoadError(f"DST_DB must be {TARGET_DATABASE!r} for this project.")
    if not is_local_host(config["DST_HOST"]):
        raise LoadError("DST_HOST must resolve to this computer; this loader only writes to local SQL Server.")
    return config


def source_connection_string(config: dict[str, str]) -> str:
    return (
        f"DRIVER={{{config['SRC_DRIVER']}}};"
        f"SERVER={config['SRC_HOST']},{config['SRC_PORT']};"
        f"DATABASE={config['SRC_DB']};"
        f"UID={quote_odbc_value(config['SRC_USER'])};"
        f"PWD={quote_odbc_value(config['SRC_PWD'])};"
        "Encrypt=yes;TrustServerCertificate=yes;"
        f"Connection Timeout={CONNECT_TIMEOUT_SECONDS};"
        "Application Name=FMCG_Extract_Load;"
    )


def destination_connection_string(config: dict[str, str]) -> str:
    return (
        f"DRIVER={{{TARGET_DRIVER}}};"
        f"SERVER={config['DST_HOST']};DATABASE={config['DST_DB']};"
        "Trusted_Connection=yes;Encrypt=yes;TrustServerCertificate=yes;"
        f"Connection Timeout={CONNECT_TIMEOUT_SECONDS};"
        "Application Name=FMCG_Extract_Load;"
    )


def sqlstate_from_error(exc: Exception) -> str:
    args = getattr(exc, "args", ())
    if args and isinstance(args[0], str) and re.fullmatch(r"[A-Z0-9]{5}", args[0]):
        return args[0]
    return "unknown"


def is_transient_source_error(exc: Exception) -> bool:
    state = sqlstate_from_error(exc)
    return state.startswith("08") or state in {"HYT00", "HYT01", "40001"}


def assert_select_only(statement: str) -> None:
    cleaned = statement.strip()
    if not re.match(r"^(SELECT|WITH)\b", cleaned, re.IGNORECASE):
        raise LoadError("Refusing to send a non-SELECT statement to the source connection.")
    if ";" in cleaned.rstrip(";"):
        raise LoadError("Refusing to send multiple SQL statements to the source connection.")


class SourceReader:
    """One active source connection; transient SELECT failures reconnect and replay."""

    def __init__(self, config: dict[str, str], logger: logging.Logger):
        if pyodbc is None:
            raise LoadError("pyodbc is missing. Install project requirements first.")
        self.connection_string = source_connection_string(config)
        self.logger = logger
        self.connection: Any = None

    def close(self) -> None:
        if self.connection is not None:
            try:
                self.connection.close()
            except Exception:
                pass
            self.connection = None

    def _connect(self) -> None:
        connection = pyodbc.connect(
            self.connection_string,
            timeout=CONNECT_TIMEOUT_SECONDS,
            autocommit=True,
        )
        # Query timeout belongs to the connection, not Cursor.timeout.
        connection.timeout = SOURCE_QUERY_TIMEOUT_SECONDS
        self.connection = connection

    def select_all(
        self,
        statement: str,
        parameters: tuple[Any, ...] = (),
    ) -> tuple[list[str], list[tuple[Any, ...]]]:
        assert_select_only(statement)
        attempts = len(SOURCE_RETRY_DELAYS) + 1
        for attempt in range(attempts):
            cursor = None
            try:
                if self.connection is None:
                    self._connect()
                cursor = self.connection.cursor()
                cursor.arraysize = FETCH_ROWS
                if parameters:
                    cursor.execute(statement, *parameters)
                else:
                    cursor.execute(statement)
                column_names = [description[0].lower() for description in cursor.description or ()]
                rows: list[tuple[Any, ...]] = []
                while True:
                    chunk = cursor.fetchmany(FETCH_ROWS)
                    if not chunk:
                        return column_names, [tuple(row) for row in rows]
                    rows.extend(tuple(row) for row in chunk)
            except pyodbc.Error as exc:
                self.close()
                state = sqlstate_from_error(exc)
                if not is_transient_source_error(exc) or attempt >= len(SOURCE_RETRY_DELAYS):
                    raise LoadError(
                        f"Source SELECT failed ({type(exc).__name__}, SQLSTATE {state})."
                    ) from None
                delay = SOURCE_RETRY_DELAYS[attempt]
                self.logger.warning(
                    "Transient source error (SQLSTATE %s); retry %d/%d in %d seconds.",
                    state,
                    attempt + 1,
                    len(SOURCE_RETRY_DELAYS),
                    delay,
                )
                time.sleep(delay)
            finally:
                if cursor is not None:
                    try:
                        cursor.close()
                    except Exception:
                        pass
        raise LoadError("Source SELECT failed after the configured retry attempts.")

    def scalar(self, statement: str, parameters: tuple[Any, ...] = ()) -> Any:
        _, rows = self.select_all(statement, parameters)
        if len(rows) != 1 or len(rows[0]) != 1:
            raise LoadError("Source scalar query did not return exactly one value.")
        return rows[0][0]


def connect_destination(config: dict[str, str]) -> Any:
    if pyodbc is None:
        raise LoadError("pyodbc is missing. Install project requirements first.")
    try:
        connection = pyodbc.connect(
            destination_connection_string(config),
            timeout=CONNECT_TIMEOUT_SECONDS,
            autocommit=False,
        )
        connection.timeout = SOURCE_QUERY_TIMEOUT_SECONDS
        cursor = connection.cursor()
        cursor.execute("SET XACT_ABORT ON")
        connection.commit()
        cursor.close()
        return connection
    except pyodbc.Error as exc:
        raise LoadError(
            f"Local SQL Server connection failed ({type(exc).__name__}, SQLSTATE {sqlstate_from_error(exc)})."
        ) from None


def destination_select_all(connection: Any, statement: str, parameters: tuple[Any, ...] = ()) -> tuple[list[str], list[tuple[Any, ...]]]:
    cursor = connection.cursor()
    try:
        if parameters:
            cursor.execute(statement, *parameters)
        else:
            cursor.execute(statement)
        names = [description[0].lower() for description in cursor.description or ()]
        rows = [tuple(row) for row in cursor.fetchall()]
        connection.commit()
        return names, rows
    except Exception:
        connection.rollback()
        raise
    finally:
        cursor.close()


def destination_scalar(connection: Any, statement: str, parameters: tuple[Any, ...] = ()) -> Any:
    _, rows = destination_select_all(connection, statement, parameters)
    if len(rows) != 1 or len(rows[0]) != 1:
        raise LoadError("Destination scalar query did not return exactly one value.")
    return rows[0][0]


def rows_as_dicts(names: list[str], rows: list[tuple[Any, ...]]) -> list[dict[str, Any]]:
    return [dict(zip(names, row)) for row in rows]


def catalog_int(value: Any) -> int | None:
    return None if value in (None, "") else int(value)


def normalize_catalog_row(row: dict[str, Any]) -> tuple[Any, ...]:
    values: list[Any] = []
    for field in CATALOG_FIELDS:
        value = row.get(field)
        if field in INTEGER_FIELDS:
            value = catalog_int(value)
        elif field == "data_type":
            value = str(value or "").lower()
        elif field == "is_nullable":
            value = str(value or "").upper()
        else:
            value = str(value or "")
        values.append(value)
    return tuple(values)


def load_snapshot_catalog() -> tuple[list[dict[str, str]], dict[str, Any], dict[str, list[str]]]:
    metadata_dir = PROJECT_ROOT / "docs" / "source_schema"
    columns_path = metadata_dir / f"{SNAPSHOT_ID}.csv"
    profile_path = metadata_dir / f"{SNAPSHOT_ID}.json"
    if not columns_path.is_file() or not profile_path.is_file():
        raise LoadError(f"Snapshot schema documentation is incomplete under {metadata_dir}.")
    with columns_path.open("r", encoding="utf-8-sig", newline="") as handle:
        columns = list(csv.DictReader(handle))
    profile = json.loads(profile_path.read_text(encoding="utf-8"))
    if profile.get("snapshot_id") != SNAPSHOT_ID:
        raise LoadError("Saved profile snapshot ID does not match the configured snapshot.")
    if profile.get("source_database") != SOURCE_DATABASE or profile.get("source_schema") != SOURCE_SCHEMA:
        raise LoadError("Saved profile belongs to a different source database or schema.")
    if set(profile.get("tables", [])) != set(TABLES) or len(columns) != profile.get("column_count"):
        raise LoadError("Saved catalog does not match the expected seven-table profile.")
    if {row.get("table_name") for row in columns} != set(TABLES):
        raise LoadError("Saved catalog is missing one or more expected tables.")

    primary_keys: dict[str, list[tuple[int, str]]] = {table: [] for table in TABLES}
    for item in profile.get("constraints", []):
        if item.get("constraint_type") == "PRIMARY KEY":
            table = item.get("table_name")
            if table not in primary_keys:
                raise LoadError("Saved primary-key catalog contains an unexpected table.")
            primary_keys[table].append((int(item["ordinal_position"]), str(item["column_name"])))
    ordered_keys: dict[str, list[str]] = {}
    for table in TABLES:
        keys = [name for _, name in sorted(primary_keys[table])]
        if not keys:
            raise LoadError(f"Saved catalog has no primary key for {table}.")
        ordered_keys[table] = keys
    sales_pk = ordered_keys["sales"]
    sales_id = next((row for row in columns if row.get("table_name") == "sales" and row.get("column_name") == "sales_id"), None)
    if sales_pk != ["sales_id"] or sales_id is None or sales_id.get("data_type", "").lower() != "int":
        raise LoadError("Keyset extraction requires sales.sales_id to be the single int primary key.")

    for table in TABLES:
        table_columns = [row for row in columns if row.get("table_name") == table]
        table_columns.sort(key=lambda row: int(row["ordinal_position"]))
        names = [row["column_name"] for row in table_columns]
        if len(names) != len(set(names)) or "_loaded_at" in names:
            raise LoadError(f"Invalid or reserved column name found in saved catalog for {table}.")
        for row in table_columns:
            quote_identifier(row["column_name"])
            normalize_catalog_row(row)
    return columns, profile, ordered_keys


TABLE_MARKS = ", ".join("?" for _ in TABLES)
SOURCE_CATALOG_SQL = f"""
SELECT TABLE_SCHEMA, TABLE_NAME, COLUMN_NAME, ORDINAL_POSITION, DATA_TYPE, IS_NULLABLE,
       CHARACTER_MAXIMUM_LENGTH, NUMERIC_PRECISION, NUMERIC_SCALE, DATETIME_PRECISION
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = ? AND TABLE_NAME IN ({TABLE_MARKS})
ORDER BY TABLE_SCHEMA, TABLE_NAME, ORDINAL_POSITION
"""
SOURCE_PK_SQL = f"""
SELECT kcu.TABLE_NAME, kcu.COLUMN_NAME, kcu.ORDINAL_POSITION
FROM INFORMATION_SCHEMA.TABLE_CONSTRAINTS AS tc
JOIN INFORMATION_SCHEMA.KEY_COLUMN_USAGE AS kcu
  ON tc.CONSTRAINT_CATALOG = kcu.CONSTRAINT_CATALOG
 AND tc.CONSTRAINT_SCHEMA = kcu.CONSTRAINT_SCHEMA
 AND tc.CONSTRAINT_NAME = kcu.CONSTRAINT_NAME
 AND tc.TABLE_SCHEMA = kcu.TABLE_SCHEMA
 AND tc.TABLE_NAME = kcu.TABLE_NAME
WHERE tc.TABLE_SCHEMA = ? AND tc.TABLE_NAME IN ({TABLE_MARKS})
  AND tc.CONSTRAINT_TYPE = 'PRIMARY KEY'
ORDER BY kcu.TABLE_NAME, kcu.ORDINAL_POSITION
"""
RAW_CATALOG_SQL = f"""
SELECT TABLE_SCHEMA, TABLE_NAME, COLUMN_NAME, ORDINAL_POSITION, DATA_TYPE, IS_NULLABLE,
       CHARACTER_MAXIMUM_LENGTH, NUMERIC_PRECISION, NUMERIC_SCALE, DATETIME_PRECISION
FROM INFORMATION_SCHEMA.COLUMNS
WHERE TABLE_SCHEMA = N'raw' AND TABLE_NAME IN ({TABLE_MARKS})
ORDER BY TABLE_SCHEMA, TABLE_NAME, ORDINAL_POSITION
"""
RAW_PK_SQL = f"""
SELECT kcu.TABLE_NAME, kcu.COLUMN_NAME, kcu.ORDINAL_POSITION
FROM INFORMATION_SCHEMA.TABLE_CONSTRAINTS AS tc
JOIN INFORMATION_SCHEMA.KEY_COLUMN_USAGE AS kcu
  ON tc.CONSTRAINT_CATALOG = kcu.CONSTRAINT_CATALOG
 AND tc.CONSTRAINT_SCHEMA = kcu.CONSTRAINT_SCHEMA
 AND tc.CONSTRAINT_NAME = kcu.CONSTRAINT_NAME
 AND tc.TABLE_SCHEMA = kcu.TABLE_SCHEMA
 AND tc.TABLE_NAME = kcu.TABLE_NAME
WHERE tc.TABLE_SCHEMA = N'raw' AND tc.TABLE_NAME IN ({TABLE_MARKS})
  AND tc.CONSTRAINT_TYPE = 'PRIMARY KEY'
ORDER BY kcu.TABLE_NAME, kcu.ORDINAL_POSITION
"""
SOURCE_HEALTH_SQL = "SELECT DB_NAME() AS database_name"
DESTINATION_HEALTH_SQL = """
SELECT DB_NAME() AS database_name,
       CONVERT(nvarchar(128), SERVERPROPERTY('MachineName')) AS machine_name,
       CONVERT(nvarchar(128), DATABASEPROPERTYEX(DB_NAME(), 'Collation')) AS database_collation
"""


def assert_catalog_matches(
    expected: list[dict[str, str]],
    actual: list[dict[str, Any]],
    label: str,
) -> None:
    expected_by_key = {(row["table_name"], row["column_name"]): row for row in expected}
    actual_by_key = {(row["table_name"], row["column_name"]): row for row in actual}
    missing = sorted(set(expected_by_key) - set(actual_by_key))
    extra = sorted(set(actual_by_key) - set(expected_by_key))
    if missing or extra:
        raise LoadError(f"{label} table/column names differ from the saved catalog (missing={missing[:3]}, extra={extra[:3]}).")
    for key, expected_row in expected_by_key.items():
        actual_row = actual_by_key[key]
        if normalize_catalog_row(expected_row) != normalize_catalog_row(actual_row):
            raise LoadError(f"{label} schema differs at {key[0]}.{key[1]} (type, length, precision, or nullability).")


def primary_key_map(rows: list[dict[str, Any]]) -> dict[str, list[str]]:
    keys: dict[str, list[tuple[int, str]]] = {table: [] for table in TABLES}
    for row in rows:
        table = row["table_name"]
        if table in keys:
            keys[table].append((int(row["ordinal_position"]), str(row["column_name"])))
    return {table: [name for _, name in sorted(items)] for table, items in keys.items()}


def verify_primary_keys(expected: dict[str, list[str]], rows: list[dict[str, Any]], label: str) -> None:
    actual = primary_key_map(rows)
    if actual != expected:
        raise LoadError(f"{label} primary keys differ from the saved catalog.")


def verify_destination_health(
    connection: Any,
    config: dict[str, str],
    profile: dict[str, Any],
) -> None:
    names, rows = destination_select_all(connection, DESTINATION_HEALTH_SQL)
    if len(rows) != 1:
        raise LoadError("Could not identify the destination database and server.")
    health = dict(zip(names, rows[0]))
    if str(health["database_name"]).casefold() != TARGET_DATABASE.casefold():
        raise LoadError("Destination connection is not using database fmcg.")
    connected_machine = str(health["machine_name"] or "").casefold().rstrip(".")
    local_machine = socket.gethostname().casefold().rstrip(".").split(".")[0]
    if connected_machine.split(".")[0] != local_machine:
        raise LoadError("Destination SQL Server reports a different machine; refusing to write remotely.")
    expected_collation = profile.get("source_database_collation")
    if expected_collation and str(health["database_collation"]).casefold() != str(expected_collation).casefold():
        raise LoadError("Local fmcg collation does not match the captured source collation.")
    if not is_local_host(config["DST_HOST"]):
        raise LoadError("DST_HOST is not a local SQL Server address.")


def verify_source_health(source: SourceReader) -> None:
    names, rows = source.select_all(SOURCE_HEALTH_SQL)
    if len(rows) != 1:
        raise LoadError("Could not identify the source database.")
    health = dict(zip(names, rows[0]))
    if str(health["database_name"]).casefold() != SOURCE_DATABASE.casefold():
        raise LoadError("Source connection is not using xomdata_dataset.")


def verify_schemas(
    source: SourceReader,
    destination: Any,
    config: dict[str, str],
    columns: list[dict[str, str]],
    profile: dict[str, Any],
    primary_keys: dict[str, list[str]],
) -> None:
    verify_source_health(source)
    verify_destination_health(destination, config, profile)

    source_names, source_rows = source.select_all(SOURCE_CATALOG_SQL, (SOURCE_SCHEMA, *TABLES))
    current_source_catalog = rows_as_dicts(source_names, source_rows)
    assert_catalog_matches(columns, current_source_catalog, "Source")
    source_pk_names, source_pk_rows = source.select_all(SOURCE_PK_SQL, (SOURCE_SCHEMA, *TABLES))
    verify_primary_keys(primary_keys, rows_as_dicts(source_pk_names, source_pk_rows), "Source")

    raw_names, raw_rows = destination_select_all(destination, RAW_CATALOG_SQL, TABLES)
    current_raw_catalog = rows_as_dicts(raw_names, raw_rows)
    expected_raw = []
    for row in columns:
        copy = dict(row)
        copy["table_schema"] = TARGET_SCHEMA
        expected_raw.append(copy)
    for table in TABLES:
        expected_raw.append(
            {
                "table_schema": TARGET_SCHEMA,
                "table_name": table,
                "column_name": "_loaded_at",
                "ordinal_position": str(1 + sum(row["table_name"] == table for row in columns)),
                "data_type": "datetime2",
                "is_nullable": "NO",
                "character_maximum_length": "",
                "numeric_precision": "",
                "numeric_scale": "",
                "datetime_precision": "7",
            }
        )
    assert_catalog_matches(expected_raw, current_raw_catalog, "Destination raw")
    raw_pk_names, raw_pk_rows = destination_select_all(destination, RAW_PK_SQL, TABLES)
    verify_primary_keys(primary_keys, rows_as_dicts(raw_pk_names, raw_pk_rows), "Destination raw")


def load_catalog_map(columns: list[dict[str, str]]) -> dict[str, list[dict[str, str]]]:
    result: dict[str, list[dict[str, str]]] = {table: [] for table in TABLES}
    for row in columns:
        result[row["table_name"]].append(row)
    for table in TABLES:
        result[table].sort(key=lambda row: int(row["ordinal_position"]))
    return result


def selected_tables(value: str | None) -> list[str]:
    if value is None:
        return list(TABLES)
    requested = [part.strip().lower() for part in value.split(",") if part.strip()]
    if not requested:
        raise LoadError("--tables must contain at least one table name.")
    unknown = sorted(set(requested) - set(TABLES))
    if unknown:
        raise LoadError("Unknown table(s) in --tables: " + ", ".join(unknown))
    if len(requested) != len(set(requested)):
        raise LoadError("--tables contains duplicate table names.")
    # Preserve the planned load order: dimensions first, sales last.
    return [table for table in TABLES if table in requested]


def positive_int(value: str) -> int:
    try:
        parsed = int(value)
    except ValueError as exc:
        raise argparse.ArgumentTypeError("must be a positive integer") from exc
    if parsed <= 0:
        raise argparse.ArgumentTypeError("must be a positive integer")
    return parsed


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Extract the profiled FMCG snapshot into local SQL Server raw tables.")
    parser.add_argument("--tables", help="Comma-separated subset of the seven source tables.")
    parser.add_argument("--batch-size", type=positive_int, default=100_000, help="sales rows per source batch (default: 100000).")
    parser.add_argument("--replace", action="store_true", help="Allow truncating selected raw tables before reload.")
    parser.add_argument("--dry-run", action="store_true", help="Check schemas/counts and print the plan without writing.")
    parser.add_argument("--max-batches", type=positive_int, help="Stop sales after N committed batches (partial-load check).")
    return parser.parse_args()


def create_logger(dry_run: bool, run_tag: str) -> tuple[logging.Logger, Path | None]:
    logger = logging.getLogger(f"fmcg.extract.{run_tag}")
    logger.setLevel(logging.INFO)
    logger.propagate = False
    logger.handlers.clear()
    formatter = logging.Formatter("%(asctime)s %(levelname)s %(message)s", "%Y-%m-%dT%H:%M:%S")
    console = logging.StreamHandler(sys.stdout)
    console.setFormatter(formatter)
    logger.addHandler(console)
    if dry_run:
        return logger, None
    log_dir = PROJECT_ROOT / "logs"
    log_dir.mkdir(parents=True, exist_ok=True)
    log_path = log_dir / f"extract_{run_tag}.log"
    file_handler = logging.FileHandler(log_path, encoding="utf-8")
    file_handler.setFormatter(formatter)
    logger.addHandler(file_handler)
    return logger, log_path


def source_table_count(source: SourceReader, table: str) -> int:
    sql = f"SELECT COUNT_BIG(*) FROM {quote_identifier(SOURCE_SCHEMA)}.{quote_identifier(table)}"
    return int(source.scalar(sql))


def destination_table_count(destination: Any, table: str) -> int:
    sql = f"SELECT COUNT_BIG(*) FROM {quote_identifier(TARGET_SCHEMA)}.{quote_identifier(table)}"
    return int(destination_scalar(destination, sql))


def display_plan(
    logger: logging.Logger,
    tables: list[str],
    source_counts: dict[str, int],
    target_counts: dict[str, int],
    args: argparse.Namespace,
) -> list[str]:
    blocked: list[str] = []
    logger.info("Snapshot: %s | selected tables: %s", SNAPSHOT_ID, ", ".join(tables))
    logger.info("%-14s %14s %14s  %s", "table", "source rows", "raw rows", "action")
    for table in tables:
        raw_count = target_counts[table]
        if raw_count and not args.replace:
            action = "BLOCKED: data exists"
            blocked.append(table)
        elif raw_count and args.replace:
            action = "TRUNCATE then reload"
        else:
            action = "load"
        if table == "sales":
            action += f" (batch={args.batch_size:,}"
            if args.max_batches:
                action += f", max batches={args.max_batches}"
            action += ")"
        logger.info("%-14s %14s %14s  %s", table, f"{source_counts[table]:,}", f"{raw_count:,}", action)
    return blocked


def maybe_truncate_targets(
    destination: Any,
    config: dict[str, str],
    profile: dict[str, Any],
    tables: list[str],
    target_counts: dict[str, int],
    logger: logging.Logger,
    dry_run: bool,
) -> None:
    to_truncate = [table for table in tables if target_counts[table] > 0]
    if not to_truncate:
        return
    action = "would remove" if dry_run else "will remove"
    for table in to_truncate:
        logger.warning("--replace %s %s existing rows from raw.%s.", action, f"{target_counts[table]:,}", table)
    if dry_run:
        return
    # Reconfirm the target just before destructive DDL; this check is local-only and read-only.
    verify_destination_health(destination, config, profile)
    cursor = destination.cursor()
    try:
        for table in to_truncate:
            cursor.execute(f"TRUNCATE TABLE {quote_identifier(TARGET_SCHEMA)}.{quote_identifier(table)}")
        destination.commit()
    except BaseException:
        destination.rollback()
        raise
    finally:
        cursor.close()
    logger.info("Truncated selected raw tables: %s", ", ".join(to_truncate))


def source_projection(columns: list[dict[str, str]]) -> str:
    expressions = []
    for column in columns:
        name = quote_identifier(column["column_name"])
        if column["data_type"].lower() == "datetime2":
            # Python datetime only has microsecond resolution; ISO text preserves SQL datetime2(7)'s 100ns digit.
            expressions.append(f"CONVERT(varchar(27), {name}, 126) AS {name}")
        else:
            expressions.append(name)
    return ", ".join(expressions)


def insert_statement(table: str, columns: list[dict[str, str]]) -> str:
    names = [quote_identifier(column["column_name"]) for column in columns]
    placeholders = ", ".join("?" for _ in names)
    return (
        f"INSERT INTO {quote_identifier(TARGET_SCHEMA)}.{quote_identifier(table)} "
        f"({', '.join(names)}) VALUES ({placeholders})"
    )


def input_sizes(columns: list[dict[str, str]]) -> list[tuple[int, int, int]]:
    """Bind parameters from the source catalog so NULL-first batches keep their SQL types."""
    if pyodbc is None:
        raise LoadError("pyodbc is missing. Install project requirements first.")
    sizes: list[tuple[int, int, int]] = []
    for column in columns:
        data_type = column["data_type"].lower()
        if data_type in {"nvarchar", "nchar"}:
            sizes.append((pyodbc.SQL_WVARCHAR, int(column["character_maximum_length"]), 0))
        elif data_type in {"varchar", "char"}:
            sizes.append((pyodbc.SQL_VARCHAR, int(column["character_maximum_length"]), 0))
        elif data_type == "int":
            sizes.append((pyodbc.SQL_INTEGER, 10, 0))
        elif data_type == "bigint":
            sizes.append((pyodbc.SQL_BIGINT, 19, 0))
        elif data_type == "smallint":
            sizes.append((pyodbc.SQL_SMALLINT, 5, 0))
        elif data_type == "tinyint":
            sizes.append((pyodbc.SQL_TINYINT, 3, 0))
        elif data_type in {"decimal", "numeric"}:
            sizes.append((pyodbc.SQL_DECIMAL, int(column["numeric_precision"]), int(column["numeric_scale"])))
        elif data_type == "date":
            sizes.append((pyodbc.SQL_TYPE_DATE, 10, 0))
        elif data_type == "datetime2":
            # datetime2 values are selected as ISO text to preserve the 7th fractional digit.
            sizes.append((pyodbc.SQL_WVARCHAR, 27, 0))
        else:
            raise LoadError(f"No fast_executemany parameter mapping is defined for SQL type {data_type!r}.")
    return sizes


def chunks(items: list[tuple[Any, ...]], size: int) -> Iterable[list[tuple[Any, ...]]]:
    for start in range(0, len(items), size):
        yield items[start : start + size]


def execute_insert_rows(destination: Any, table: str, columns: list[dict[str, str]], rows: list[tuple[Any, ...]]) -> None:
    if not rows:
        return
    sql = insert_statement(table, columns)
    cursor = destination.cursor()
    try:
        cursor.setinputsizes(input_sizes(columns))
        cursor.fast_executemany = True
        for batch in chunks(rows, INSERT_ROWS):
            cursor.executemany(sql, batch)
    finally:
        cursor.close()


def source_table_select(table: str, columns: list[dict[str, str]], keys: list[str]) -> str:
    order = ", ".join(quote_identifier(key) for key in keys)
    return (
        f"SELECT {source_projection(columns)} FROM {quote_identifier(SOURCE_SCHEMA)}.{quote_identifier(table)} "
        f"ORDER BY {order}"
    )


def load_small_table(
    source: SourceReader,
    destination: Any,
    table: str,
    columns: list[dict[str, str]],
    keys: list[str],
    planned_source_count: int,
    logger: logging.Logger,
) -> int:
    started = time.monotonic()
    _, rows = source.select_all(source_table_select(table, columns, keys))
    if len(rows) != planned_source_count:
        raise LoadError(
            f"Source row count for {table} changed during planning ({planned_source_count:,} to {len(rows):,}); table was not loaded."
        )
    try:
        execute_insert_rows(destination, table, columns, rows)
        destination.commit()
    except BaseException:
        destination.rollback()
        raise
    elapsed = time.monotonic() - started
    logger.info("Loaded %-12s rows=%s elapsed=%.1fs", table, f"{len(rows):,}", elapsed)
    return len(rows)


def load_sales(
    source: SourceReader,
    destination: Any,
    columns: list[dict[str, str]],
    planned_source_count: int,
    batch_size: int,
    max_batches: int | None,
    summary: dict[str, Any],
    logger: logging.Logger,
) -> bool:
    key_index = next(index for index, column in enumerate(columns) if column["column_name"] == "sales_id")
    projection = source_projection(columns)
    table_name = f"{quote_identifier(SOURCE_SCHEMA)}.{quote_identifier('sales')}"
    batch_number = 0
    rows_written = 0
    last_committed_key: int | None = None
    started = time.monotonic()

    while True:
        if last_committed_key is None:
            query = f"SELECT TOP (?) {projection} FROM {table_name} ORDER BY {quote_identifier('sales_id')}"
            parameters: tuple[Any, ...] = (batch_size,)
        else:
            query = (
                f"SELECT TOP (?) {projection} FROM {table_name} "
                f"WHERE {quote_identifier('sales_id')} > ? ORDER BY {quote_identifier('sales_id')}"
            )
            parameters = (batch_size, last_committed_key)
        _, rows = source.select_all(query, parameters)
        if not rows:
            break

        ids = [row[key_index] for row in rows]
        if any(value is None for value in ids) or any(left >= right for left, right in zip(ids, ids[1:])):
            raise LoadError("sales_id values in a source batch are null, duplicated, or not strictly increasing.")
        new_last_key = int(ids[-1])
        if last_committed_key is not None and new_last_key <= last_committed_key:
            raise LoadError("The sales keyset did not advance; stopping to prevent a duplicate loop.")

        # One transaction per source batch; last_committed_key moves only after commit succeeds.
        try:
            execute_insert_rows(destination, "sales", columns, rows)
            destination.commit()
        except BaseException:
            destination.rollback()
            raise

        batch_number += 1
        rows_written += len(rows)
        last_committed_key = new_last_key
        summary["rows_written"] = rows_written
        summary["batches_committed"] = batch_number
        summary["last_committed_sales_id"] = last_committed_key

        elapsed = max(time.monotonic() - started, 0.001)
        rate = rows_written / elapsed
        remaining_rows = max(planned_source_count - rows_written, 0)
        remaining_seconds = remaining_rows / rate if rate > 0 else 0.0
        percent = 100.0 * rows_written / planned_source_count if planned_source_count else 100.0
        estimated_batches = math.ceil(planned_source_count / batch_size) if planned_source_count else 0
        logger.info(
            "sales batch %s/%s rows=%s last_sales_id=%s rate=%.0f rows/s elapsed=%.1fs eta=%.1fs progress=%.2f%%",
            batch_number,
            estimated_batches if estimated_batches else "0",
            f"{len(rows):,}",
            last_committed_key,
            rate,
            elapsed,
            remaining_seconds,
            min(percent, 100.0),
        )
        if max_batches is not None and batch_number >= max_batches:
            break

    partial = bool(max_batches is not None and rows_written < planned_source_count)
    summary["rows_written"] = rows_written
    summary["batches_committed"] = batch_number
    summary["last_committed_sales_id"] = last_committed_key
    summary["elapsed_seconds"] = round(time.monotonic() - started, 3)
    if partial:
        logger.warning(
            "PARTIAL sales copy by --max-batches: committed %s of estimated %s rows; this mismatch is intentional.",
            f"{rows_written:,}",
            f"{planned_source_count:,}",
        )
    return partial


def verify_table_counts(
    source: SourceReader,
    destination: Any,
    table: str,
    rows_written: int,
    planned_source_count: int,
    partial: bool,
    logger: logging.Logger,
) -> dict[str, int]:
    source_count = source_table_count(source, table)
    raw_count = destination_table_count(destination, table)
    result = {"source_rows": source_count, "raw_rows": raw_count, "rows_written": rows_written}
    if rows_written != raw_count:
        raise LoadError(
            f"Quick count failed for {table}: rows_written={rows_written:,}, raw={raw_count:,}."
        )
    if partial:
        logger.warning(
            "PARTIAL count check for %s: raw=%s, current source=%s (planned source=%s).",
            table,
            f"{raw_count:,}",
            f"{source_count:,}",
            f"{planned_source_count:,}",
        )
        return result
    if source_count != raw_count or source_count != planned_source_count:
        raise LoadError(
            f"Quick count failed for {table}: planned source={planned_source_count:,}, "
            f"current source={source_count:,}, raw={raw_count:,}."
        )
    logger.info("Quick count OK for %-12s source=%s raw=%s", table, f"{source_count:,}", f"{raw_count:,}")
    return result


def write_json_summary(path: Path, data: dict[str, Any]) -> None:
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def log_final_summary(logger: logging.Logger, summary: dict[str, Any]) -> None:
    logger.info("Final table summary:")
    logger.info("%-14s %14s %14s %14s %10s %10s", "table", "source rows", "rows written", "raw rows", "status", "seconds")
    for table, item in summary.get("tables", {}).items():
        logger.info(
            "%-14s %14s %14s %14s %10s %10s",
            table,
            f"{item.get('source_rows', item.get('source_rows_planned', 0)):,}",
            f"{item.get('rows_written', 0):,}",
            f"{item.get('raw_rows', item.get('raw_rows_before', 0)):,}",
            item.get("status", "UNKNOWN"),
            f"{item.get('elapsed_seconds', 0.0):.1f}",
        )
        if item.get("last_committed_sales_id") is not None:
            logger.info("  sales_id last committed: %s", item["last_committed_sales_id"])
    logger.info("Run status: %s", summary.get("status", "UNKNOWN"))


def main() -> int:
    args = parse_args()
    if args.max_batches is not None and args.tables is not None:
        try:
            if "sales" not in selected_tables(args.tables):
                raise LoadError("--max-batches can be used only when sales is selected.")
        except LoadError as exc:
            print(f"EXTRACT FAILED: {exc}", file=sys.stderr)
            return 1
    try:
        tables = selected_tables(args.tables)
    except LoadError as exc:
        print(f"EXTRACT FAILED: {exc}", file=sys.stderr)
        return 1

    run_id = str(uuid4())
    run_tag = utc_now().strftime("%Y%m%dT%H%M%SZ")
    started_at = utc_now().isoformat()
    logger, log_path = create_logger(args.dry_run, run_tag)
    run_summary: dict[str, Any] = {
        "run_id": run_id,
        "snapshot_id": SNAPSHOT_ID,
        "started_at_utc": started_at,
        "status": "RUNNING",
        "dry_run": args.dry_run,
        "replace": args.replace,
        "selected_tables": tables,
        "batch_size": args.batch_size,
        "max_batches": args.max_batches,
        "tables": {},
        "log_file": str(log_path.relative_to(PROJECT_ROOT)) if log_path else None,
    }
    exit_code = 0
    source: SourceReader | None = None
    destination = None
    try:
        if pyodbc is None:
            raise LoadError("pyodbc is missing. Install project requirements first.")
        config = load_config()
        columns, profile, primary_keys = load_snapshot_catalog()
        catalog = load_catalog_map(columns)
        source = SourceReader(config, logger)
        destination = connect_destination(config)

        # Verify source database, full source schema, destination locality, raw columns and keys before any write.
        verify_schemas(source, destination, config, columns, profile, primary_keys)
        source_counts = {table: source_table_count(source, table) for table in tables}
        target_counts = {table: destination_table_count(destination, table) for table in tables}
        destination.commit()
        blocked = display_plan(logger, tables, source_counts, target_counts, args)
        for table in tables:
            run_summary["tables"][table] = {
                "source_rows_planned": source_counts[table],
                "raw_rows_before": target_counts[table],
                "rows_written": 0,
                "status": "PLANNED",
            }

        if blocked:
            run_summary["status"] = "BLOCKED_EXISTING_DATA"
            for table in blocked:
                run_summary["tables"][table]["status"] = "BLOCKED"
            logger.error(
                "Blocked before any writes because raw data exists in: %s. Add --replace to reload those selected tables.",
                ", ".join(blocked),
            )
            exit_code = 2
        elif args.dry_run:
            maybe_truncate_targets(destination, config, profile, tables, target_counts, logger, dry_run=True)
            run_summary["status"] = "DRY_RUN_OK"
            for item in run_summary["tables"].values():
                item["status"] = "DRY_RUN"
            logger.info("Dry run complete. No table or log file was written.")
        else:
            maybe_truncate_targets(destination, config, profile, tables, target_counts, logger, dry_run=False)
            for table in tables:
                item = run_summary["tables"][table]
                item["status"] = "LOADING"
                table_started = time.monotonic()
                if table == "sales":
                    partial = load_sales(
                        source,
                        destination,
                        catalog[table],
                        source_counts[table],
                        args.batch_size,
                        args.max_batches,
                        item,
                        logger,
                    )
                else:
                    rows_written = load_small_table(
                        source,
                        destination,
                        table,
                        catalog[table],
                        primary_keys[table],
                        source_counts[table],
                        logger,
                    )
                    item["rows_written"] = rows_written
                    partial = False
                item["elapsed_seconds"] = round(time.monotonic() - table_started, 3)
                counts = verify_table_counts(
                    source,
                    destination,
                    table,
                    int(item["rows_written"]),
                    source_counts[table],
                    partial,
                    logger,
                )
                item.update(counts)
                item["status"] = "PARTIAL" if partial else "OK"
            run_summary["status"] = "PARTIAL" if any(
                item.get("status") == "PARTIAL" for item in run_summary["tables"].values()
            ) else "SUCCEEDED"
    except ExistingDataBlocked as exc:
        logger.error("%s", exc)
        run_summary["status"] = "BLOCKED_EXISTING_DATA"
        exit_code = 2
    except KeyboardInterrupt:
        logger.warning("Interrupted by Ctrl+C. The active destination transaction was rolled back.")
        run_summary["status"] = "INTERRUPTED"
        run_summary["rerun_guidance"] = "Use --replace to clear selected partial tables before a full reload."
        exit_code = 130
    except Exception as exc:
        state = sqlstate_from_error(exc) if isinstance(exc, Exception) else "unknown"
        if isinstance(exc, LoadError):
            logger.error("Extraction failed: %s", exc)
        else:
            logger.error("Extraction failed (%s, SQLSTATE %s). No automatic destination retry was attempted.", type(exc).__name__, state)
        run_summary["status"] = "FAILED"
        run_summary["error_class"] = type(exc).__name__
        for item in run_summary["tables"].values():
            if item.get("status") == "LOADING":
                item["status"] = "FAILED"
        run_summary["rerun_guidance"] = "Review the log; use --replace to clear selected partial tables before a full reload."
        exit_code = 1
    finally:
        if source is not None:
            source.close()
        if destination is not None:
            try:
                destination.commit()
            except Exception:
                try:
                    destination.rollback()
                except Exception:
                    pass
            destination.close()
        run_summary["finished_at_utc"] = utc_now().isoformat()
        if not args.dry_run:
            log_final_summary(logger, run_summary)
            summary_path = PROJECT_ROOT / "logs" / f"extract_{run_tag}.json"
            try:
                write_json_summary(summary_path, run_summary)
                logger.info("Run summary: %s", summary_path.relative_to(PROJECT_ROOT))
            except OSError as exc:
                logger.error("Could not write JSON summary (%s).", type(exc).__name__)
                if exit_code == 0:
                    exit_code = 1
        if log_path:
            for handler in list(logger.handlers):
                handler.flush()
                handler.close()
                logger.removeHandler(handler)
    return exit_code


if __name__ == "__main__":
    raise SystemExit(main())
