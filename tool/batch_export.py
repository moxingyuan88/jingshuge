#!/usr/bin/env python3
"""Run reproducible per-book CLI exports with resumable state."""

from __future__ import annotations

import argparse
import concurrent.futures
import csv
import hashlib
import json
import os
import re
import subprocess
import tempfile
from pathlib import Path
from typing import Any


def digest(path: Path) -> str:
    hasher = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            hasher.update(chunk)
    return hasher.hexdigest()


def load_items(path: Path) -> list[dict[str, Any]]:
    if path.suffix.lower() == ".csv":
        with path.open(encoding="utf-8-sig", newline="") as source:
            reader = csv.DictReader(source, strict=True)
            fields = reader.fieldnames or []
            if "input" not in fields or len(fields) != len(set(fields)):
                raise ValueError("CSV 需要 input 列且列名不得重复")
            structured = {"chapters", "volume_starts", "layout", "metadata", "protect", "watermarks"}
            value = []
            for row in reader:
                if None in row or None in row.values():
                    raise ValueError(f"CSV 第 {reader.line_num} 行列数不符")
                value.append({k: json.loads(v) if k in structured else v
                              for k, v in row.items() if v != ""})
    else:
        value = json.loads(path.read_text(encoding="utf-8-sig"))
    if isinstance(value, dict):
        value = value.get("books")
    if not isinstance(value, list) or not value:
        raise ValueError("批量清单必须是非空数组或包含 books 数组的对象")
    items: list[dict[str, Any]] = []
    for index, item in enumerate(value, 1):
        if not isinstance(item, dict) or not isinstance(item.get("input"), str):
            raise ValueError(f"第 {index} 项缺少 input")
        if not item["input"].strip() or not isinstance(item.get("watermarks", False), bool):
            raise ValueError(f"第 {index} 项输入为空或 watermarks 不是布尔值")
        if "format" in item and item["format"] not in ("epub", "azw3", "kfx", "txt"):
            raise ValueError(f"第 {index} 项格式不受支持")
        items.append(item)
    return items


def prepare(base: Path, item: dict, out_dir: Path | None) -> tuple[Path, Path, dict, list[Path]]:
    allowed = {"input", "output", "format", "title", "author", "cover", "plan", "rules_file",
               "protect", "fingerprint", "volume_starts", "chapters", "metadata", "layout", "watermarks"}
    if item.keys() - allowed:
        raise ValueError("清单含未知字段")
    if not isinstance(item.get("protect", []), list) or not all(isinstance(v, str) for v in item.get("protect", [])):
        raise ValueError("protect 需要字符串数组")
    source = (base / item["input"]).resolve()
    assets = [source]
    plan = {"schema_version": 1}
    origin = base
    if item.get("plan"):
        path = (base / item["plan"]).resolve()
        assets.append(path)
        origin = path.parent
        plan = json.loads(path.read_text(encoding="utf-8-sig"))
        if not isinstance(plan, dict):
            raise ValueError("计划需要 JSON 对象")
    for key in ("title", "author", "cover", "volume_starts", "chapters", "metadata", "layout"):
        if key in item:
            plan[key] = item[key]
    for section, key, override in [(plan, "cover", "cover"), (plan.get("layout", {}), "font_file", "layout")]:
        if not isinstance(section, dict):
            raise ValueError("layout 需要 JSON 对象")
        if section.get(key):
            asset = ((base if override in item else origin) / section[key]).resolve()
            assets.append(asset)
            section[key] = str(asset)
    if item.get("rules_file"):
        assets.append((base / item["rules_file"]).resolve())
    if item.get("output"):
        output = (base / item["output"]).resolve()
    elif out_dir is not None:
        title = re.sub(r'[<>:"/\\|?*\x00-\x1f]', "_", plan.get("title") or source.stem).strip(" .")
        if not title or re.fullmatch(r"(?i)(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])", title.split(".")[0]):
            raise ValueError("无效书名，需指定 output")
        output = (out_dir / f"{title}.{item.get('format', 'epub')}").resolve()
        if output.parent != out_dir.resolve():
            raise ValueError("输出名超出指定目录")
    else:
        raise ValueError("缺少 output 或 --out-dir")
    if output.suffix.lower() not in (".epub", ".azw3", ".kfx", ".txt"):
        raise ValueError("输出格式不受支持")
    if "format" in item and output.suffix.lower() != "." + item["format"]:
        raise ValueError("output 扩展名与 format 不一致")
    return source, output, plan, assets


def atomic_save(path: Path, state: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile("w", encoding="utf-8", dir=path.parent, delete=False) as f:
        json.dump(state, f, ensure_ascii=False, indent=2)
        f.flush()
        os.fsync(f.fileno())
    try:
        os.replace(f.name, path)
    finally:
        Path(f.name).unlink(missing_ok=True)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("--cli", type=Path, required=True)
    parser.add_argument("--state", type=Path, required=True)
    parser.add_argument("--out-dir", type=Path)
    parser.add_argument("--jobs", type=int, default=1)
    parser.add_argument("--retry", type=int, default=1)
    parser.add_argument("--only", type=int, help="只处理清单中的第 N 本，从 1 开始")
    args = parser.parse_args()
    if not 1 <= args.jobs <= 32 or not 0 <= args.retry <= 5:
        parser.error("--jobs 需为 1 到 32，--retry 需为 0 到 5")
    try:
        manifest, cli, checkpoint = (p.resolve() for p in (args.manifest, args.cli, args.state))
        items = load_items(manifest)
        if args.only is not None and not 1 <= args.only <= len(items):
            raise ValueError("--only 索引越界")
        jobs = [prepare(manifest.parent, item, args.out_dir) for item in items]
        outputs = {job[1] for job in jobs}
        inputs = {manifest, cli, *(p for job in jobs for p in job[3])}
        if len(outputs) != len(items) or outputs & inputs or checkpoint in outputs | inputs:
            raise ValueError("输出、状态或依赖路径冲突")
        binary = digest(cli)
        state = {"schema_version": 2, "manifest": str(manifest), "results": {}}
        if checkpoint.exists():
            old = json.loads(checkpoint.read_text(encoding="utf-8"))
            if (not isinstance(old, dict) or old.get("schema_version") != 2 or
                    old.get("manifest") != str(manifest) or not isinstance(old.get("results"), dict)):
                raise ValueError("状态与清单不匹配")
            state["results"] = {str(i): old["results"][str(i)] for i in range(len(items))
                                if str(i) in old["results"]}
        results = state["results"]

        def task(i: int) -> dict:
            item = items[i]
            source, output, plan, assets = jobs[i]
            old = results.get(str(i), {})
            try:
                hashes = [digest(p) for p in assets]
                config = json.dumps([binary, item, str(output), hashes], sort_keys=True).encode()
                key = hashlib.sha256(config).hexdigest()
                previous = old if old.get("status") == "ok" else old.get("previous", {})
                if output.exists():
                    actual = digest(output)
                    if previous.get("key") == key and previous.get("output_sha256") == actual:
                        return previous
                    return {"status": "failed", "reason": "配置或成品变化，已有目标未覆盖",
                            "previous": previous, "output_sha256": actual,
                            "config_changed": previous.get("key") != key,
                            "output_changed": previous.get("output_sha256") != actual}
                output.parent.mkdir(parents=True, exist_ok=True)
                with tempfile.TemporaryDirectory() as temp:
                    plan_path = Path(temp) / "plan.json"
                    plan_path.write_text(json.dumps(plan, ensure_ascii=False), encoding="utf-8")
                    command = [str(cli), "export", "--json", "--plan", str(plan_path), "--out", str(output)]
                    if item.get("rules_file"):
                        command.extend(["--rules-file", str(assets[-1])])
                    if item.get("watermarks"):
                        command.append("--watermarks")
                    if item.get("fingerprint"):
                        command.extend(["--fingerprint", item["fingerprint"]])
                    for value in item.get("protect", []):
                        command.extend(["--protect", value])
                    command.extend(["--", str(source)])
                    for attempt in range(1, args.retry + 2):
                        proc = subprocess.run(command, capture_output=True, check=False)
                        if proc.returncode == 0 and output.is_file():
                            receipt = json.loads(proc.stdout)["results"][0]["result"]
                            actual = digest(output)
                            if actual != receipt["output_hash"] or hashes != [digest(p) for p in assets]:
                                return {"status": "failed", "reason": "导出期间输入或输出已变化"}
                            return {"status": "ok", "attempt": attempt, "key": key,
                                    "input_sha256": hashes[0], "output_sha256": actual,
                                    "changed": previous.get("output_sha256", actual) != actual,
                                    "delta": {k: receipt[k] - previous[k] for k in ("applied", "volumes", "chapters")
                                              if k in previous},
                                    **{k: receipt[k] for k in ("applied", "volumes", "chapters")}}
                return {"status": "failed", "attempt": args.retry + 1, "exit_code": proc.returncode}
            except (OSError, ValueError, KeyError, TypeError) as exc:
                return {"status": "failed", "reason": type(exc).__name__}

        indices = [args.only - 1] if args.only else range(len(items))
        with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
            futures = {pool.submit(task, i): i for i in indices}
            for future in concurrent.futures.as_completed(futures):
                results[str(futures[future])] = future.result()
                state["retry_indices"] = [i+1 for i in range(len(items))
                                          if results.get(str(i), {}).get("status") == "failed"]
                atomic_save(checkpoint, state)
        print(json.dumps(state, ensure_ascii=True, indent=2))
        return int(any(results[str(i)]["status"] != "ok" for i in indices))
    except (OSError, ValueError, TypeError, AttributeError, csv.Error) as error:
        parser.error(str(error))


if __name__ == "__main__":
    raise SystemExit(main())
