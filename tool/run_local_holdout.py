"""Replay anonymous TXT holdouts and verify complete decoded source coverage.

From the repository root, run
    python -B tool/run_local_holdout.py --cli target/release/jingshuge.exe --run alpha3-structure --reference alpha2-structure

This tool does not open archives. The private, ignored holdout directory contains
samples.json and inputs/H001.txt, etc. Control hashes come from a successful
100-book structure comparison. No original names, CLI output or text are saved.
"""
from __future__ import annotations

import argparse
from collections import Counter
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
import time

if __package__:
    from . import compare_txt_structure as structure
    from . import run_txt_diagnostics as diag
else:
    import compare_txt_structure as structure
    import run_txt_diagnostics as diag


ROOT = Path(__file__).resolve().parents[1] / "target" / "holdout-alpha3"
CONTROLS = ROOT.parent / "local-baseline" / "v2-structure-alpha2-release" / "results.json"
STAGE = "holdout_structure"
MAX_BYTES = 10 * 1024 * 1024
Failure = diag.DiagnosticFailure
check = structure._check


def _controls(path: Path) -> set[str]:
    doc = structure._json(path.read_bytes())
    summary, rows = doc["summary"], doc["results"]
    check(summary["stage"] == structure.STAGE and summary["schema_version"] == 1
          and summary["samples"] == summary["succeeded"] == len(rows) == 100
          and summary["failed"] == 0, "incomplete_controls")
    hashes = set()
    for row in rows:
        sha = structure._digest(row["sha256_before"])
        check(row["input_unchanged"] is True and row["sha256_after"] == sha
              and row["result"]["source_coverage_verified"] is True, "unverified_control")
        hashes.add(sha)
    check(len(hashes) == len(rows), "duplicate_controls")
    return hashes


def _regular(path: Path) -> None:
    check(path.resolve(strict=True) == path.absolute() and path.is_file()
          and not path.is_symlink(), "invalid_local_file")


def _inputs(root: Path, controls: set[str]) -> list[tuple[Path, str, int]]:
    manifest = root / "samples.json"
    _regular(manifest)
    doc = structure._json(manifest.read_bytes())
    samples = doc["samples"]
    check(doc["schema_version"] == 1 and type(samples) is list and 1 <= len(samples) <= 100,
          "invalid_manifest")
    seen, files = set(), []
    for n, sample in enumerate(samples, 1):
        sid = f"H{n:03}"
        check(sample["sample_id"] == sid, "invalid_sample_id")
        sha = structure._digest(sample["sha256"])
        size = diag._uint(sample["input_bytes"])
        check(0 < size <= MAX_BYTES, "invalid_size")
        check(sha not in controls, "control_overlap")
        check(sha not in seen, "duplicate_holdout")
        seen.add(sha)
        path = root / "inputs" / (sid + ".txt")
        _regular(path)
        check(path.stat().st_size == size and diag._snapshot(path) == (sha, size), "manifest_mismatch")
        files.append((path, sha, size))
    return files


def _verify(result: object, raw: bytes) -> dict:
    diag._object(result, {"input_bytes", "encoding", "book"})
    check(diag._uint(result["input_bytes"]) == len(raw), "input_byte_count_mismatch")
    offsets, _, text = structure._source(raw, result["encoding"])
    book = diag._object(result["book"], {
        "total_lines", "decoded_utf8_bytes", "nul_character_count", "strict_count",
        "segment_loose", "loose", "decisions", "volumes",
    })
    check(diag._uint(book["total_lines"]) == len(offsets) - 1
          and diag._uint(book["decoded_utf8_bytes"]) == offsets[-1]
          and diag._uint(book["nul_character_count"]) == text.count("\0"), "decoded_statistics_mismatch")
    check(type(book["loose"]) is bool and type(book["segment_loose"]) is bool
          and diag._uint(book["strict_count"]) <= book["total_lines"], "invalid_mode_or_counts")
    decisions = diag._object(book["decisions"], structure.DECISIONS)
    for value in decisions.values():
        diag._uint(value)
    volumes, chapters = structure._rust_rows(book, offsets)
    # _rust_rows checked inclusive/exclusive line and byte boundaries. Rejoin
    # the slices in the exact order in which a consumer would read the book.
    source = memoryview(text.encode("utf8"))
    rebuilt = hashlib.sha256()
    for volume in book["volumes"]:
        spans = [volume["lead"], *(c["source"] for c in volume["chapters"])]
        for span in spans:
            rebuilt.update(source[span["start_byte"]:span["end_byte_exclusive"]])
    check(rebuilt.digest() == hashlib.sha256(source).digest(), "reconstruction_mismatch")
    canonical = json.dumps(book, sort_keys=True, separators=(",", ":"), ensure_ascii=True)
    return {
        "encoding": result["encoding"], "volumes": len(volumes), "chapters": len(chapters),
        "total_lines": book["total_lines"], "decoded_utf8_bytes": len(source),
        "nul_character_count": book["nul_character_count"], "loose": book["loose"],
        "decoded_utf8_sha256": rebuilt.hexdigest(),
        "structure_sha256": hashlib.sha256(canonical.encode("ascii")).hexdigest(),
    }


def _run_dir(root: Path, name: str) -> Path:
    check(type(name) is str and re.fullmatch(r"[a-z0-9][a-z0-9_-]{0,62}", name)
          and name != "inputs", "invalid_run_name")
    path = root / name
    check(path.resolve() == path.absolute() and not path.is_symlink(), "invalid_run_directory")
    return path


def _reference(path: Path, expected: set[str]) -> dict[str, str]:
    _regular(path)
    doc = structure._json(path.read_bytes())
    check(doc["summary"]["stage"] == STAGE and doc["summary"]["schema_version"] == 1
          and doc["summary"]["failed"] == 0 and len(doc["results"]) == len(expected), "invalid_reference")
    index = {structure._digest(r["sha256"]): structure._digest(r["result"]["structure_sha256"])
             for r in doc["results"] if r["input_unchanged"] is True}
    check(set(index) == expected, "reference_inputs_mismatch")
    return index


def _launch(args):
    return subprocess.run(args, capture_output=True, stdin=subprocess.DEVNULL, timeout=60, check=False,
                          creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))


def run(cli: Path, name: str, *, reference: str | None = None, root: Path = ROOT,
        controls: Path = CONTROLS, runner=_launch) -> dict:
    started = time.perf_counter()
    try:
        check(root.resolve(strict=True) == root.absolute() and root.is_dir(), "invalid_holdout_root")
        root = root.absolute()
        cli = cli.resolve(strict=True)
        _regular(cli)
        cli_sha = diag._snapshot(cli)[0]
        files = _inputs(root, _controls(controls))
        output = _run_dir(root, name)
        check(not output.exists(), "run_already_exists")
        previous = None
        if reference is not None:
            previous = _reference(_run_dir(root, reference) / "results.json", {sha for _, sha, _ in files})
    except (OSError, ValueError, KeyError, TypeError, RuntimeError) as exc:
        raise Failure("invalid_holdout_inputs") from exc
    rows = []
    for path, sha, size in files:
        row = {"sample_id": path.stem, "sha256": sha, "input_bytes": size}
        rows.append(row)
        try:
            completed = runner([str(cli), "structure", "--json", "--titles", "--", str(path)])
            parsed = structure._cli_result(completed, path)
            with path.open("rb") as source:
                raw = source.read(size + 1)
            check(len(raw) == size and hashlib.sha256(raw).hexdigest() == sha, "input_changed")
            row["result"] = _verify(parsed, raw)
            if previous is not None:
                row["matches_reference"] = row["result"]["structure_sha256"] == previous[sha]
        except Failure as exc:
            row["error"] = exc.code
        except subprocess.TimeoutExpired:
            row["error"] = "cli_timeout"
        except (KeyError, TypeError, ValueError, OSError, RuntimeError):
            row["error"] = "cli_or_input_invalid"
    for row, (path, sha, size) in zip(rows, files, strict=True):
        try:
            _regular(path)
            row["input_unchanged"] = path.stat().st_size == size and diag._snapshot(path) == (sha, size)
        except (Failure, OSError, RuntimeError):
            row["input_unchanged"] = False
        if not row["input_unchanged"]:
            row.pop("result", None)
            row.pop("matches_reference", None)
            row["error"] = "input_changed"
    verified = [r["result"] for r in rows if "result" in r]
    summary = {
        "schema_version": 1, "stage": STAGE, "cli_sha256": cli_sha,
        "samples": len(rows), "controls": 100, "control_hash_overlap": 0,
        "succeeded": len(verified), "failed": len(rows) - len(verified),
        "input_sha256_unchanged": sum(row["input_unchanged"] for row in rows),
        "source_coverage_verified": len(verified), "decoded_reconstructions_verified": len(verified),
        "input_bytes": sum(row["input_bytes"] for row in rows),
        "encodings": dict(Counter(r["encoding"] for r in verified)),
        "books_without_chapters": sum(r["chapters"] == 0 for r in verified),
        **{k: sum(r[k] for r in verified) for k in
           ("volumes", "chapters", "total_lines", "decoded_utf8_bytes", "nul_character_count")},
        "elapsed_seconds": round(time.perf_counter() - started, 3),
    }
    if previous is not None:
        summary["structures_different"] = sum(r.get("matches_reference") is False for r in rows)
    try:
        check(diag._snapshot(cli)[0] == cli_sha, "cli_changed")
        output.mkdir()
        diag._write_json(output / "results.json", {"summary": summary, "results": rows})
        diag._write_json(output / "summary.json", summary)
    except OSError as exc:
        raise Failure("report_write_failed") from exc
    return summary


def main(arguments=None) -> int:
    parser = argparse.ArgumentParser(description="复跑已脱敏命名的本机留出集，核对卷章范围与完整重建。")
    parser.add_argument("--cli", required=True, type=Path)
    parser.add_argument("--run", required=True, help="新的本机报告目录名")
    parser.add_argument("--reference", help="以往成功的目录名，按输入散列逐本核对结构")
    args = parser.parse_args(arguments)
    try:
        summary = run(args.cli, args.run, reference=args.reference)
    except Failure as exc:
        print(f"留出集检查失败，错误码 {exc.code}。", file=sys.stderr)
        return 2
    print(json.dumps(summary, indent=2))
    return int(bool(summary["failed"] or summary.get("structures_different")))


if __name__ == "__main__":
    raise SystemExit(main())
