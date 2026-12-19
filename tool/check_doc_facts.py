"""Fail CI on stale release facts, broken local links or machine-specific paths."""
from __future__ import annotations

import argparse
import json
import re
from datetime import date
from pathlib import Path
from urllib.parse import unquote

ROOT = Path(__file__).resolve().parents[1]


INDEX_START = "<!-- docs-index:start -->"
INDEX_END = "<!-- docs-index:end -->"


def indexed_readme(root: Path) -> str:
    text = (root / "README.md").read_text(encoding="utf-8")
    intro, start, rest = text.partition(INDEX_START)
    _, end, tail = rest.partition(INDEX_END)
    if not start or not end or INDEX_START in rest or INDEX_END in tail:
        raise ValueError("README 文档目录标记缺失或重复")
    links = []
    for doc in sorted((root / "docs").glob("*.md")):
        heading = doc.read_text(encoding="utf-8-sig").splitlines()[0]
        if not heading.startswith("# "):
            raise ValueError(f"{doc.name} 缺少一级标题")
        links.append(f"- [{heading[2:].strip()}](docs/{doc.name})")
    return intro + start + "\n" + "\n".join(links) + "\n" + end + tail


def check(root: Path) -> list[str]:
    release = json.loads((root / "version.json").read_text(encoding="utf-8"))
    version = release["version"]
    date.fromisoformat(release["date"])
    api = re.search(r"ENGINE_API_VERSION:\s*u32\s*=\s*(\d+)", (root / "crates/engine/src/lib.rs").read_text(encoding="utf-8"))[1]
    failures = []
    if indexed_readme(root) != (root / "README.md").read_text(encoding="utf-8"):
        failures.append("README 文档索引过期，请运行 python -B tool/check_doc_facts.py --update-index")
    for path in [root / "README.md", root / "tool/README.md", *sorted((root / "docs").rglob("*.md"))]:
        text = path.read_text(encoding="utf-8")
        for i, line in enumerate(text.splitlines(), 1):
            issues = []
            if re.search(r"(?i)\b[A-Z]:[\\/](?!path[\\/]to[\\/])", line):
                issues.append("本机路径")
            if re.search(r"\d+\.\d+\.\d+-alpha\.\d+|现有\s*\d+\s*项测试", line):
                issues.append("过期阶段或手写测试数")
            if re.search(r"交接目录|Releases/\d", line):
                issues.append("仓库外交接目录引用")
            if re.search(r"-WithCliOnly|两种便携\s*ZIP|不含\s*CLI\s*两种", line):
                issues.append("过期双包或死参数描述")
            if any(v != api for v in re.findall(r"(?:API|引擎接口|桥接接口)\s*v(\d+)", line)):
                issues.append("接口版本不同步")
            if any(v != version for v in re.findall(r"(?:RELEASE_NOTES_|jingshuge-|当前正式版[： ]*v?)(\d+\.\d+\.\d+)", line)):
                issues.append("发布版本不同步")
            for link in re.findall(r"\]\(([^)\s]+)\)", line):
                target = unquote(link.split("#")[0])
                if target and not re.match(r"^[a-z]+:|^/", target) and not (path.parent / target).exists():
                    issues.append("失效相对链接")
            if issues:
                failures.append(f"{path.relative_to(root)}:{i}: {', '.join(issues)}")
    return failures


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--update-index", action="store_true", help="按 docs 中的一级标题更新 README 目录")
    if parser.parse_args().update_index:
        (ROOT / "README.md").write_text(indexed_readme(ROOT), encoding="utf-8")
    errors = check(ROOT)
    print("\n".join(errors) if errors else "documentation facts ok")
    raise SystemExit(bool(errors))
