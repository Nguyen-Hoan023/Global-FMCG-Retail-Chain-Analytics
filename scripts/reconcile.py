"""Reconcile the FMCG source snapshot with local raw tables without changing raw."""

from __future__ import annotations

import argparse
import json
import logging
import math
import sys
from datetime import date, datetime
from decimal import Decimal
from pathlib import Path
from typing import Any
from uuid import uuid4

from extract_load import (
    PROJECT_ROOT,
    SOURCE_SCHEMA,
    TABLES,
    TARGET_SCHEMA,
    LoadError,
    SourceReader,
    connect_destination,
    destination_select_all,
    load_catalog_map,
    load_config,
    load_snapshot_catalog,
    quote_identifier,
    selected_tables,
    utc_now,
    verify_schemas,
)


NUMERIC_TYPES = {"tinyint", "smallint", "int", "bigint", "decimal", "numeric", "money", "smallmoney"}
FLOAT_TYPES = {"float", "real"}
TEXT_TYPES = {"char", "varchar", "nchar", "nvarchar", "text", "ntext"}
BINARY_TYPES = {"binary", "varbinary", "image", "xml"}
DATE_TYPES = {"date"}
DATETIME_TYPES = {"datetime", "datetime2", "smalldatetime", "datetimeoffset"}
AUDIT_COLUMNS = {
    "run_id",
    "table_name",
    "metric_name",
    "source_value_json",
    "raw_value_json",
    "result",
    "checked_at_utc",
    "notes",
}
FLOAT_REL_TOLERANCE = 1e-12
FLOAT_ABS_TOLERANCE = 1e-9


def metric_name(column: str, suffix: str) -> str:
    name = f"{column}__{suffix}"
    if len(name) > 128:
        raise LoadError(f"Metric name is too long for SQL Server: {name}")
    return name


def expression(sql: str, alias: str) -> str:
    return f"{sql} AS {quote_identifier(alias)}"


def aggregate_expressions(columns: list[dict[str, str]]) -> list[str]:
    expressions = [expression("COUNT_BIG(*)", "row_count")]
    for column in columns:
        name = column["column_name"]
        value = quote_identifier(name)
        data_type = column["data_type"].lower()
        expressions.append(expression(f"COUNT_BIG({value})", metric_name(name, "nonnull_count")))

        if data_type in NUMERIC_TYPES:
            if data_type in {"decimal", "numeric"}:
                scale = int(column.get("numeric_scale") or 0)
                total = f"SUM(CONVERT(decimal(38,{scale}), {value}))"
                zero = f"CONVERT(decimal(38,{scale}), 0)"
            else:
                total = f"SUM(CONVERT(decimal(38,0), {value}))"
                zero = "CONVERT(decimal(38,0), 0)"
            expressions.extend(
                [
                    expression(f"MIN({value})", metric_name(name, "min")),
                    expression(f"MAX({value})", metric_name(name, "max")),
                    expression(f"COALESCE({total}, {zero})", metric_name(name, "sum")),
                ]
            )
        elif data_type in FLOAT_TYPES:
            expressions.extend(
                [
                    expression(f"MIN({value})", metric_name(name, "min")),
                    expression(f"MAX({value})", metric_name(name, "max")),
                    expression(f"COALESCE(SUM(CONVERT(float, {value})), CONVERT(float, 0))", metric_name(name, "sum")),
                ]
            )
        elif data_type in TEXT_TYPES:
            expressions.append(
                expression(
                    "COALESCE(SUM(CONVERT(decimal(38,0), DATALENGTH(" + value + "))), CONVERT(decimal(38,0), 0))",
                    metric_name(name, "byte_sum"),
                )
            )
            if data_type not in {"text", "ntext"}:
                expressions.extend(
                    [
                        expression(f"MIN({value})", metric_name(name, "min")),
                        expression(f"MAX({value})", metric_name(name, "max")),
                    ]
                )
        elif data_type in BINARY_TYPES:
            expressions.append(
                expression(
                    "COALESCE(SUM(CONVERT(decimal(38,0), DATALENGTH(" + value + "))), CONVERT(decimal(38,0), 0))",
                    metric_name(name, "byte_sum"),
                )
            )
        elif data_type in DATE_TYPES:
            day_number = f"DATEDIFF_BIG(day, CONVERT(date, '19000101', 112), {value})"
            expressions.extend(
                [
                    expression(f"MIN({value})", metric_name(name, "min")),
                    expression(f"MAX({value})", metric_name(name, "max")),
                    expression(
                        f"COALESCE(SUM(CONVERT(decimal(38,0), {day_number})), CONVERT(decimal(38,0), 0))",
                        metric_name(name, "day_sum"),
                    ),
                ]
            )
        elif data_type in DATETIME_TYPES:
            # This keeps datetime2's seventh fractional-second digit inside SQL Server.
            ticks = (
                "CONVERT(decimal(38,0), DATEDIFF_BIG(second, CONVERT(datetime2(7), '19000101', 112), "
                + value
                + ")) * CONVERT(decimal(38,0), 10000000) + "
                "CONVERT(decimal(38,0), DATEPART(nanosecond, "
                + value
                + ") / 100)"
            )
            expressions.extend(
                [
                    expression(f"MIN({value})", metric_name(name, "min")),
                    expression(f"MAX({value})", metric_name(name, "max")),
                    expression(
                        f"COALESCE(SUM({ticks}), CONVERT(decimal(38,0), 0))",
                        metric_name(name, "tick_sum"),
                    ),
                ]
            )
        else:
            raise LoadError(f"No E5 metric definition for catalog type {data_type!r} ({name}).")
    return expressions


def aggregate_sql(schema: str, table: str, columns: list[dict[str, str]]) -> str:
    fields = ",\n       ".join(aggregate_expressions(columns))
    return f"SELECT {fields}\nFROM {quote_identifier(schema)}.{quote_identifier(table)}"


def query_metrics(source: SourceReader, destination: Any, table: str, columns: list[dict[str, str]]) -> tuple[dict[str, Any], dict[str, Any]]:
    source_sql = aggregate_sql(SOURCE_SCHEMA, table, columns)
    raw_sql = aggregate_sql(TARGET_SCHEMA, table, columns)
    source_names, source_rows = source.select_all(source_sql)
    raw_names, raw_rows = destination_select_all(destination, raw_sql)
    if len(source_rows) != 1 or len(raw_rows) != 1:
        raise LoadError(f"Aggregate query for {table} did not return exactly one row on both sides.")
    if source_names != raw_names:
        raise LoadError(f"Aggregate metric names differ between source and raw for {table}.")
    return dict(zip(source_names, source_rows[0])), dict(zip(raw_names, raw_rows[0]))


def values_match(source_value: Any, raw_value: Any) -> bool:
    if source_value is None or raw_value is None:
        return source_value is None and raw_value is None
    if isinstance(source_value, float) or isinstance(raw_value, float):
        return math.isclose(float(source_value), float(raw_value), rel_tol=FLOAT_REL_TOLERANCE, abs_tol=FLOAT_ABS_TOLERANCE)
    return source_value == raw_value


def json_value(value: Any) -> str:
    def encode(item: Any) -> str:
        if isinstance(item, Decimal):
            return format(item, "f")
        if isinstance(item, (date, datetime)):
            return item.isoformat()
        raise TypeError(f"Cannot serialize {type(item).__name__}")

    return json.dumps(value, default=encode, ensure_ascii=False, separators=(",", ":"))


def metric_rows(table: str, source_metrics: dict[str, Any], raw_metrics: dict[str, Any]) -> list[dict[str, Any]]:
    if source_metrics.keys() != raw_metrics.keys():
        raise LoadError(f"Metric names differ between source and raw for {table}.")
    return [
        {
            "table_name": table,
            "metric_name": name,
            "source_value": source_metrics[name],
            "raw_value": raw_metrics[name],
            "result": "MATCH" if values_match(source_metrics[name], raw_metrics[name]) else "MISMATCH",
            "notes": "aggregate metric",
        }
        for name in source_metrics
    ]


def deep_sql(schema: str, columns: list[dict[str, str]]) -> str:
    checksum_columns = ", ".join(quote_identifier(column["column_name"]) for column in columns)
    return (
        "SELECT COUNT_BIG(*) AS [row_count], CHECKSUM_AGG(CHECKSUM("
        + checksum_columns
        + ")) AS [row_checksum], "
        + "SUM(CONVERT(decimal(38,0), [sales_id]) * CONVERT(decimal(38,0), CHECKSUM("
        + checksum_columns
        + "))) AS [weighted_checksum] "
        + f"FROM {quote_identifier(schema)}.[sales] WHERE [sales_id] >= ? AND [sales_id] <= ?"
    )


def deep_rows(
    source: SourceReader,
    destination: Any,
    columns: list[dict[str, str]],
    source_metrics: dict[str, Any],
    chunk_size: int,
    drill: bool,
) -> list[dict[str, Any]]:
    start_id = source_metrics.get("sales_id__min")
    end_id = source_metrics.get("sales_id__max")
    if start_id is None or end_id is None:
        return []
    source_sql = deep_sql(SOURCE_SCHEMA, columns)
    raw_sql = deep_sql(TARGET_SCHEMA, columns)
    rows: list[dict[str, Any]] = []
    low = int(start_id)
    upper = int(end_id)
    while low <= upper:
        high = min(low + chunk_size - 1, upper)
        source_names, source_result = source.select_all(source_sql, (low, high))
        raw_names, raw_result = destination_select_all(destination, raw_sql, (low, high))
        if source_names != raw_names or len(source_result) != 1 or len(raw_result) != 1:
            raise LoadError(f"Deep check failed to return one comparable result for sales_id {low}-{high}.")
        source_value = dict(zip(source_names, source_result[0]))
        raw_value = dict(zip(raw_names, raw_result[0]))
        matches = values_match(source_value, raw_value)
        if drill and not matches:
            print(f"DEEP MISMATCH sales_id {low}-{high}: source={json_value(source_value)} raw={json_value(raw_value)}")
        rows.append(
            {
                "table_name": "sales",
                "metric_name": f"deep_checksum_sales_id_{low}_{high}",
                "source_value": source_value,
                "raw_value": raw_value,
                "result": "MATCH" if matches else "MISMATCH",
                "notes": "diagnostic checksum by sales_id range; a mismatch requires investigation",
            }
        )
        low = high + 1
    return rows


def verify_audit_table(destination: Any) -> None:
    sql = """
    SELECT c.name
    FROM sys.columns AS c
    WHERE c.object_id = OBJECT_ID(N'audit.load_audit')
    """
    names, rows = destination_select_all(destination, sql)
    columns = {str(row[0]).lower() for row in rows}
    missing = sorted(AUDIT_COLUMNS - columns)
    if missing:
        raise LoadError(
            "audit.load_audit has the old or incomplete design; run sql/02_audit_reconcile.sql first. "
            + "Missing: "
            + ", ".join(missing)
        )


def latest_extract_warning(metrics_by_table: dict[str, dict[str, Any]]) -> None:
    paths = sorted((PROJECT_ROOT / "logs").glob("extract_*.json"), key=lambda path: path.stat().st_mtime, reverse=True)
    for path in paths:
        try:
            payload = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            continue
        if payload.get("status") != "SUCCEEDED" or payload.get("snapshot_id") != "fmcg_initial":
            continue
        for table, metrics in metrics_by_table.items():
            logged = payload.get("tables", {}).get(table, {}).get("source_rows")
            if logged is not None and int(logged) != int(metrics["row_count"]):
                print(
                    f"WARNING: source {table} now has {metrics['row_count']:,} rows; E4 log {path.name} recorded {int(logged):,}.",
                    file=sys.stderr,
                )
        return
    print("WARNING: no successful E4 summary was found in logs; source drift cannot be checked.", file=sys.stderr)


def write_audit(destination: Any, run_id: str, rows: list[dict[str, Any]]) -> None:
    statement = """
    INSERT INTO audit.load_audit
        (run_id, table_name, metric_name, source_value_json, raw_value_json, result, checked_at_utc, notes)
    VALUES (?, ?, ?, ?, ?, ?, SYSUTCDATETIME(), ?)
    """
    payload = [
        (
            run_id,
            row["table_name"],
            row["metric_name"],
            json_value(row["source_value"]),
            json_value(row["raw_value"]),
            row["result"],
            row["notes"],
        )
        for row in rows
    ]
    cursor = destination.cursor()
    try:
        cursor.executemany(statement, payload)
        destination.commit()
    except BaseException:
        destination.rollback()
        raise
    finally:
        cursor.close()


def report(rows: list[dict[str, Any]], tables: list[str]) -> int:
    mismatch_count = 0
    print(f"{'table':<14} {'metrics':>8} {'mismatches':>12}")
    for table in tables:
        table_rows = [row for row in rows if row["table_name"] == table]
        mismatches = [row for row in table_rows if row["result"] == "MISMATCH"]
        mismatch_count += len(mismatches)
        print(f"{table:<14} {len(table_rows):>8,} {len(mismatches):>12,}")
        for row in mismatches:
            print(
                f"  {row['metric_name']}: source={json_value(row['source_value'])} raw={json_value(row['raw_value'])}",
                file=sys.stderr,
            )
    return mismatch_count


def positive_int(value: str) -> int:
    try:
        parsed = int(value)
    except ValueError as exc:
        raise argparse.ArgumentTypeError("must be a positive integer") from exc
    if parsed <= 0:
        raise argparse.ArgumentTypeError("must be a positive integer")
    return parsed


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Reconcile the source FMCG snapshot with local raw tables.")
    parser.add_argument("--tables", help="Comma-separated subset of the seven tables; defaults to all tables.")
    parser.add_argument("--deep", action="store_true", help="Add sales_id-range checksum diagnostics for sales.")
    parser.add_argument("--drill", action="store_true", help="Print every deep sales block that differs; requires --deep.")
    parser.add_argument("--deep-chunk-size", type=positive_int, default=100_000, help="sales_id range size for --deep (default: 100000).")
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    if args.drill and not args.deep:
        print("RECONCILIATION ERROR: --drill requires --deep.", file=sys.stderr)
        return 2
    try:
        tables = selected_tables(args.tables)
        if args.deep and "sales" not in tables:
            raise LoadError("--deep requires sales to be selected.")
        logging.basicConfig(level=logging.WARNING, format="%(asctime)s %(levelname)s %(message)s")
        logger = logging.getLogger("fmcg.reconcile")
        config = load_config()
        columns, profile, primary_keys = load_snapshot_catalog()
        catalog = load_catalog_map(columns)
        source = SourceReader(config, logger)
        destination = connect_destination(config)
        try:
            verify_schemas(source, destination, config, columns, profile, primary_keys)
            verify_audit_table(destination)
            rows: list[dict[str, Any]] = []
            source_metrics_by_table: dict[str, dict[str, Any]] = {}
            for table in tables:
                source_metrics, raw_metrics = query_metrics(source, destination, table, catalog[table])
                source_metrics_by_table[table] = source_metrics
                rows.extend(metric_rows(table, source_metrics, raw_metrics))
            latest_extract_warning(source_metrics_by_table)
            if args.deep:
                rows.extend(
                    deep_rows(
                        source,
                        destination,
                        catalog["sales"],
                        source_metrics_by_table["sales"],
                        args.deep_chunk_size,
                        args.drill,
                    )
                )
            run_id = str(uuid4())
            write_audit(destination, run_id, rows)
            mismatches = report(rows, tables)
            print(f"Audit run_id: {run_id}")
            print("RECONCILIATION MATCHED" if mismatches == 0 else f"RECONCILIATION MISMATCHED: {mismatches} metric(s) differ.")
            return 0 if mismatches == 0 else 1
        finally:
            source.close()
            destination.close()
    except Exception as exc:
        print(f"RECONCILIATION ERROR: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
