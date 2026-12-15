"""Run read-only TXT candidate diagnostics and save anonymous local statistics.

Use from the repository root with
    python -B tool/run_txt_diagnostics.py --cli target/release/jingshuge.exe --dataset <directory>
This script measures line candidates only. For chapter boundaries use compare_txt_structure.py.
Only anonymous IDs, hashes, statistics, and structured errors are persisted.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
from typing import Callable, Sequence


SCHEMA_VERSION = 1
STAGE = "line_candidates_only"
WINDOWS_COMMAND_LIMIT = 32767
DEFAULT_OUTPUT = Path("target/local-baseline/v2-diagnostic")
ENCODINGS = {"utf8", "utf8_bom", "utf16_le_bom", "utf16_be_bom", "gb18030"}
OPERATIONS = {"open", "metadata", "read"}
IO_KINDS = {
    "not_found", "permission_denied", "invalid_input", "interrupted",
    "unexpected_eof", "out_of_memory", "other",
}
STAT_FIELDS = (
    "input_bytes", "decoded_characters", "total_lines", "nul_character_count",
    "strict_candidate_count", "loose_candidate_count", "loose_only_candidate_count",
)
RESULT_FIELDS = {
    "schema_version", "stage", "encoding", *STAT_FIELDS,
    "preview_limit", "preview_truncated", "preview",
}
Runner = Callable[[Sequence[str]], subprocess.CompletedProcess[bytes]]


class DiagnosticFailure(Exception):
    """A fixed error code that contains no source names, paths, or CLI text."""

    def __init__(self, code: str):
        super().__init__(code)
        self.code = code


def _inside(path: Path, directory: Path) -> bool:
    return path == directory or directory in path.parents


def _paths(cli: Path, dataset: Path, output: Path) -> tuple[Path, Path, Path]:
    try:
        cli, dataset, output = cli.resolve(), dataset.resolve(), output.resolve()
        if not dataset.is_dir():
            raise DiagnosticFailure("dataset_not_directory")
        if _inside(output, dataset):
            raise DiagnosticFailure("output_inside_dataset")
        if not cli.is_file():
            raise DiagnosticFailure("cli_not_file")
        if output.exists() and not output.is_dir():
            raise DiagnosticFailure("output_not_directory")
        return cli, dataset, output
    except (OSError, RuntimeError, ValueError) as error:
        raise DiagnosticFailure("path_unavailable") from error


def discover_txt(dataset: Path) -> list[Path]:
    """Discover TXT files, rejecting external links and skipping directory links."""
    files: list[Path] = []

    def failed(_: OSError) -> None:
        raise DiagnosticFailure("dataset_discovery_failed")

    try:
        dataset = dataset.resolve(strict=True)

        def contained(path: Path) -> None:
            if not _inside(path.resolve(strict=True), dataset):
                raise DiagnosticFailure("dataset_external_link")

        for current, directories, names in os.walk(dataset, onerror=failed, followlinks=False):
            contained(Path(current))
            retained_directories = []
            for name in directories:
                path = Path(current, name)
                contained(path)
                # os.walk does not consistently treat Windows junctions as links.
                if not path.is_symlink() and not getattr(path, "is_junction", lambda: False)():
                    retained_directories.append(name)
            directories[:] = retained_directories
            for name in names:
                path = Path(current, name)
                if path.suffix.casefold() == ".txt":
                    contained(path)
                    if path.is_file():
                        files.append(path)
    except (OSError, RuntimeError, ValueError) as error:
        raise DiagnosticFailure("dataset_discovery_failed") from error
    return sorted(files, key=lambda path: (
        str(path.relative_to(dataset)).casefold(), str(path.relative_to(dataset)),
    ))


def command_units(arguments: Sequence[str]) -> int:
    """Count the exact quoted Windows command in UTF-16 units, including NUL."""
    command = subprocess.list2cmdline(arguments)
    return len(command.encode("utf-16-le", errors="surrogatepass")) // 2 + 1


def make_batches(cli: Path, files: Sequence[Path], limit: int = WINDOWS_COMMAND_LIMIT) -> list[list[Path]]:
    if type(limit) is not int or not 1 <= limit <= WINDOWS_COMMAND_LIMIT:
        raise DiagnosticFailure("invalid_command_limit")
    prefix = [str(cli), "inspect", "--json", "--preview", "0", "--"]
    batches: list[list[Path]] = []
    batch: list[Path] = []
    for path in files:
        if command_units([*prefix, *map(str, batch), str(path)]) > limit:
            if not batch:
                raise DiagnosticFailure("command_argument_too_long")
            batches.append(batch)
            batch = []
            if command_units([*prefix, str(path)]) > limit:
                raise DiagnosticFailure("command_argument_too_long")
        batch.append(path)
    if batch:
        batches.append(batch)
    return batches


def _snapshot(path: Path) -> tuple[str, int]:
    digest = hashlib.sha256()
    size = 0
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
            size += len(chunk)
    return digest.hexdigest(), size


def _io_kind(error: OSError) -> str:
    if isinstance(error, FileNotFoundError):
        return "not_found"
    if isinstance(error, PermissionError):
        return "permission_denied"
    if isinstance(error, InterruptedError):
        return "interrupted"
    return "other"


def run_cli(arguments: Sequence[str]) -> subprocess.CompletedProcess[bytes]:
    return subprocess.run(
        arguments, capture_output=True, check=False,
        creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
    )


def _reject(code: str) -> None:
    raise DiagnosticFailure(code)


def _object(value: object, fields: set[str]) -> dict:
    if type(value) is not dict or set(value) != fields:
        _reject("unexpected_fields")
    return value


def _uint(value: object) -> int:
    if type(value) is not int or not 0 <= value <= 2**64 - 1:
        _reject("invalid_unsigned_integer")
    return value


def _version(value: dict) -> None:
    if type(value["schema_version"]) is not int or value["schema_version"] != SCHEMA_VERSION:
        _reject("schema_version_mismatch")
    if value["stage"] != STAGE:
        _reject("stage_mismatch")


def _validate_result(value: object, size: int) -> dict:
    result = _object(value, RESULT_FIELDS)
    _version(result)
    if type(result["encoding"]) is not str or result["encoding"] not in ENCODINGS:
        _reject("invalid_encoding")
    statistics = {key: _uint(result[key]) for key in STAT_FIELDS}
    if statistics["input_bytes"] != size:
        _reject("input_byte_count_mismatch")
    characters = statistics["decoded_characters"]
    lines = statistics["total_lines"]
    strict = statistics["strict_candidate_count"]
    loose = statistics["loose_candidate_count"]
    if loose != strict + statistics["loose_only_candidate_count"]:
        _reject("candidate_count_mismatch")
    if not 0 <= loose <= lines <= characters <= size:
        _reject("count_bounds_mismatch")
    if bool(lines) != bool(characters):
        _reject("line_count_mismatch")
    if statistics["nul_character_count"] > characters:
        _reject("nul_count_mismatch")
    if type(result["preview"]) is not list or result["preview"]:
        _reject("nonempty_preview")
    if type(result["preview_limit"]) is not int or result["preview_limit"] != 0:
        _reject("preview_limit_mismatch")
    if type(result["preview_truncated"]) is not bool or result["preview_truncated"] != bool(loose):
        _reject("preview_truncation_mismatch")
    return {"encoding": result["encoding"], **statistics}


def _validate_error(value: object) -> dict:
    if type(value) is not dict or type(value.get("code")) is not str:
        _reject("invalid_error")
    code = value["code"]
    if code in {"unsupported_extension", "not_a_regular_file"}:
        return dict(_object(value, {"code"}))
    if code == "file_too_large":
        error = _object(value, {"code", "limit_bytes", "observed_bytes"})
        limit = _uint(error["limit_bytes"])
        observed = _uint(error["observed_bytes"])
        if observed <= limit:
            _reject("invalid_size_error")
        return {"code": code, "limit_bytes": limit, "observed_bytes": observed}
    if code == "read_failed":
        error = _object(value, {"code", "operation", "kind"})
        if type(error["operation"]) is not str or error["operation"] not in OPERATIONS:
            _reject("invalid_read_operation")
        if type(error["kind"]) is not str or error["kind"] not in IO_KINDS:
            _reject("invalid_io_kind")
        return dict(error)
    if code == "decode_failed":
        error = _object(value, {"code", "encoding"})
        if type(error["encoding"]) is not str or error["encoding"] not in ENCODINGS:
            _reject("invalid_encoding")
        return dict(error)
    _reject("unknown_error_code")


def _unique_object(pairs: list[tuple[str, object]]) -> dict:
    result = {}
    for key, value in pairs:
        if key in result:
            _reject("duplicate_json_key")
        result[key] = value
    return result


def validate_batch(completed: subprocess.CompletedProcess[bytes], files: Sequence[Path], sizes: Sequence[int]) -> list[dict]:
    """Accept the exact versioned CLI protocol and return a private-data-free copy."""
    if type(completed.returncode) is not int or completed.returncode not in (0, 1):
        _reject("invalid_exit_code")
    if completed.stderr not in (b"", ""):
        _reject("unexpected_stderr")
    if not isinstance(completed.stdout, (bytes, str)):
        _reject("invalid_stdout")
    try:
        document = json.loads(
            completed.stdout, object_pairs_hook=_unique_object,
            parse_constant=lambda _: _reject("nonfinite_json_number"),
        )
    except (ValueError, UnicodeError, RecursionError) as error:
        raise DiagnosticFailure("invalid_json") from error
    document = _object(document, {"schema_version", "stage", "results"})
    _version(document)
    if type(document["results"]) is not list or len(document["results"]) != len(files):
        _reject("result_count_mismatch")
    sanitized = []
    for item, path, size in zip(document["results"], files, sizes, strict=True):
        if type(item) is not dict or set(item) not in ({"path", "result"}, {"path", "error"}):
            _reject("unexpected_fields")
        if type(item["path"]) is not str or item["path"] != str(path):
            _reject("result_path_mismatch")
        if "result" in item:
            sanitized.append({"result": _validate_result(item["result"], size)})
        else:
            sanitized.append({"error": _validate_error(item["error"])})
    if completed.returncode != int(any("error" in item for item in sanitized)):
        _reject("exit_code_mismatch")
    return sanitized


def _write_json(path: Path, document: dict) -> None:
    temporary: Path | None = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w", encoding="utf-8", newline="\n", dir=path.parent,
            prefix=".txt-diagnostic-", suffix=".tmp", delete=False,
        ) as target:
            temporary = Path(target.name)
            json.dump(document, target, ensure_ascii=False, indent=2, allow_nan=False)
            target.write("\n")
        os.replace(temporary, path)
    finally:
        if temporary is not None:
            temporary.unlink(missing_ok=True)


def run_diagnostics(
    cli: Path, dataset: Path, output: Path = DEFAULT_OUTPUT, expected_count: int = 100,
    *, runner: Runner = run_cli, command_limit: int = WINDOWS_COMMAND_LIMIT,
) -> dict:
    """Hash before and after every run, validate batches, and persist anonymous data.

    The output directory may be reused. Existing results.json and summary.json
    are replaced atomically per file. The dataset directory is always read-only.
    """
    if type(expected_count) is not int or expected_count < 0:
        raise DiagnosticFailure("invalid_expected_count")
    cli, dataset, output = _paths(Path(cli), Path(dataset), Path(output))
    files = discover_txt(dataset)
    if len(files) != expected_count:
        raise DiagnosticFailure("unexpected_file_count")
    batches = make_batches(cli, files, command_limit)
    records: dict[Path, dict] = {}
    started = time.perf_counter()
    for index, path in enumerate(files, 1):
        record = {"sample_id": f"{index:03d}", "sha256_before": None, "input_bytes_before": None}
        try:
            record["sha256_before"], record["input_bytes_before"] = _snapshot(path)
        except OSError as error:
            record["error"] = {"code": "input_read_failed", "operation": "hash_before", "kind": _io_kind(error)}
        records[path] = record
    batch_count = 0
    for batch in batches:
        batch = [path for path in batch if "error" not in records[path]]
        if not batch:
            continue
        batch_count += 1
        arguments = [str(cli), "inspect", "--json", "--preview", "0", "--", *map(str, batch)]
        try:
            completed = runner(arguments)
            sanitized = validate_batch(completed, batch, [records[path]["input_bytes_before"] for path in batch])
        except DiagnosticFailure as error:
            sanitized = [{"error": {"code": "cli_protocol_invalid", "reason": error.code}} for _ in batch]
        except subprocess.TimeoutExpired:
            sanitized = [{"error": {"code": "cli_timeout"}} for _ in batch]
        except OSError as error:
            sanitized = [{"error": {"code": "cli_launch_failed", "kind": _io_kind(error)}} for _ in batch]
        for path, item in zip(batch, sanitized, strict=True):
            records[path].update(item)
    for path, record in records.items():
        record["sha256_after"], record["input_bytes_after"] = None, None
        try:
            record["sha256_after"], record["input_bytes_after"] = _snapshot(path)
        except OSError as error:
            record.pop("result", None)
            record["error"] = {"code": "input_read_failed", "operation": "hash_after", "kind": _io_kind(error)}
        record["input_unchanged"] = (
            record["sha256_before"] is not None
            and record["sha256_before"] == record["sha256_after"]
            and record["input_bytes_before"] == record["input_bytes_after"]
        )
        if record["sha256_before"] is not None and record["sha256_after"] is not None and not record["input_unchanged"]:
            record.pop("result", None)
            record["error"] = {"code": "input_changed"}
    results = list(records.values())
    totals = {key: 0 for key in STAT_FIELDS}
    encoding_counts = {key: 0 for key in sorted(ENCODINGS)}
    for item in results:
        if "result" in item:
            for key in STAT_FIELDS:
                totals[key] += item["result"][key]
            encoding_counts[item["result"]["encoding"]] += 1
    summary = {
        "schema_version": SCHEMA_VERSION, "stage": STAGE,
        "samples": len(results), "succeeded": sum("result" in item for item in results),
        "failed": sum("error" in item for item in results),
        "input_sha256_unchanged": sum(item["input_unchanged"] for item in results),
        "batch_count": batch_count, "elapsed_seconds": round(time.perf_counter() - started, 3),
        "encoding_counts": encoding_counts, "totals": totals,
    }
    try:
        output.mkdir(parents=True, exist_ok=True)
        if _inside(output.resolve(), dataset):
            raise DiagnosticFailure("output_inside_dataset")
        _write_json(output / "results.json", {"schema_version": SCHEMA_VERSION, "stage": STAGE, "results": results})
        _write_json(output / "summary.json", summary)
    except (OSError, ValueError) as error:
        raise DiagnosticFailure("output_write_failed") from error
    return summary


def main(arguments: Sequence[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="只读检查 TXT 候选，保存匿名统计与输入校验值。")
    parser.add_argument("--cli", type=Path, required=True, help="净书阁 CLI 可执行文件")
    parser.add_argument("--dataset", type=Path, required=True, help="递归扫描的 TXT 数据目录")
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT, help="本地匿名报告目录，可重复使用")
    parser.add_argument("--expected-count", type=int, default=100, help="预期 TXT 数量，默认 100")
    options = parser.parse_args(arguments)
    try:
        summary = run_diagnostics(options.cli, options.dataset, options.output, options.expected_count)
    except DiagnosticFailure as error:
        print(f"诊断失败，错误码 {error.code}。", file=sys.stderr)
        return 2
    print(json.dumps(summary, ensure_ascii=False, indent=2, allow_nan=False))
    return int(summary["failed"] > 0 or summary["input_sha256_unchanged"] != summary["samples"])


if __name__ == "__main__":
    raise SystemExit(main())
