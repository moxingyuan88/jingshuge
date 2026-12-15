"""Collect registry crate license texts from an offline Cargo metadata snapshot.

Run with
    python -B tool/collect_rust_notices.py --metadata target/cargo-metadata.json --output target/rust-notices
The output must be a new directory. Missing texts are reported without failing.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
import re
import sys


LICENSE_PREFIXES = ("LICENSE", "LICENCE", "COPYING", "NOTICE", "UNLICENSE")
SAFE_COMPONENT = re.compile(r"[A-Za-z0-9_+.-]+\Z")


def _component(value: object) -> str:
    if not isinstance(value, str) or value in (".", "..") or not SAFE_COMPONENT.fullmatch(value):
        raise ValueError("invalid_package_identity")
    return value


def _inside(path: Path, directory: Path) -> bool:
    return path.is_relative_to(directory)


def collect_notices(metadata: Path, output: Path) -> dict:
    """Read cached license files and create a path-independent JSON index."""
    document = json.loads(metadata.read_text(encoding="utf-8-sig"))
    if not isinstance(document, dict) or not isinstance(document.get("packages"), list):
        raise ValueError("invalid_metadata")
    workspace = set(document.get("workspace_members", []))
    packages = []
    for package in document["packages"]:
        if package.get("id") in workspace:
            continue
        source = package.get("source")
        if not isinstance(source, str) or not source.startswith("registry+"):
            continue
        name = _component(package.get("name"))
        version = _component(package.get("version"))
        root = Path(package["manifest_path"]).resolve().parent
        packages.append((name, version, source, root, package))
    packages.sort(key=lambda item: item[:3])

    output = output.absolute()
    resolved_output = output.resolve()
    if output.exists() or output.is_symlink():
        raise ValueError("output_already_exists")
    if any(_inside(resolved_output, item[3]) for item in packages):
        raise ValueError("output_inside_crate")

    identities: dict[str, int] = {}
    for name, version, *_ in packages:
        identity = f"{name}-{version}"
        identities[identity] = identities.get(identity, 0) + 1

    entries = []
    missing = []
    payloads: list[tuple[str, bytes]] = []
    directories: set[str] = set()
    for name, version, source, root, package in packages:
        directory = f"{name}-{version}"
        if identities[directory] > 1:
            directory += "-" + hashlib.sha256(source.encode("utf-8")).hexdigest()[:12]
        if directory in directories:
            raise ValueError("duplicate_package_identity")
        directories.add(directory)
        issues: set[str] = set()
        candidates = []
        try:
            candidates.extend(sorted(
                (path for path in root.iterdir()
                 if path.name.upper().startswith(LICENSE_PREFIXES)
                 or (name == "r-efi" and path.name == "AUTHORS")),
                key=lambda path: path.name.casefold(),
            ))
        except OSError:
            issues.add("crate_directory_unreadable")
        declared = package.get("license_file")
        if declared:
            if not isinstance(declared, str):
                issues.add("invalid_license_file")
            else:
                candidates.append(root / declared)
        files = []
        seen: set[Path] = set()
        for candidate in candidates:
            try:
                resolved = candidate.resolve()
                if not _inside(resolved, root):
                    issues.add("license_path_outside_crate")
                    continue
                if resolved in seen:
                    continue
                seen.add(resolved)
                if not resolved.is_file():
                    if declared and candidate == root / declared:
                        issues.add("declared_license_missing")
                    continue
                data = resolved.read_bytes()
                # r-efi distributes its MIT grant in AUTHORS alongside the attribution.
                if name == "r-efi" and candidate.name == "AUTHORS" and not (
                    b"AUTHORS-MIT:" in data and b"Permission is hereby granted" in data
                ):
                    issues.add("missing_authors_license")
                    continue
            except (OSError, RuntimeError):
                issues.add("license_file_unreadable")
                continue
            relative = resolved.relative_to(root)
            destination = (Path(directory) / relative).as_posix()
            payloads.append((destination, data))
            files.append({
                "path": destination,
                "bytes": len(data),
                "sha256": hashlib.sha256(data).hexdigest(),
            })
        entry = {
            "name": name,
            "version": version,
            "license": package.get("license"),
            "directory": directory,
            "files": sorted(files, key=lambda item: item["path"]),
            "issues": sorted(issues),
        }
        entries.append(entry)
        if not files:
            missing.append({"name": name, "version": version, "reason": "license_text_not_found"})

    index = {
        "schema_version": 1,
        "package_count": len(entries),
        "file_count": len(payloads),
        "packages": entries,
        "missing": missing,
    }
    output.mkdir(parents=True, exist_ok=False)
    for relative, data in payloads:
        path = output / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
    (output / "index.json").write_text(
        json.dumps(index, ensure_ascii=False, indent=2) + "\n", encoding="utf-8", newline="\n",
    )
    return index


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--metadata", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    arguments = parser.parse_args(argv)
    try:
        index = collect_notices(arguments.metadata, arguments.output)
    except (OSError, ValueError, KeyError, TypeError):
        print("License collection failed. Check metadata and use a new writable output directory.", file=sys.stderr)
        return 1
    print(f"Collected {index['file_count']} license files for {index['package_count']} registry packages.")
    print(f"Missing license texts for {len(index['missing'])} packages.")
    for package in index["missing"]:
        print(f"  {package['name']} {package['version']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
