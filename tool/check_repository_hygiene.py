from __future__ import annotations

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
FORBIDDEN = (
    re.compile(r'EPUB\s*电子书', re.I),
    re.compile(r'external[-_]epub[-_]check', re.I),
    re.compile(r'[a-z]:[\\/]+净书阁导出', re.I),
    re.compile(r'[a-z]:[\\/]+users[\\/]+', re.I),
)
TEXT_SUFFIXES = {'.md', '.dart', '.rs', '.py', '.ps1', '.mjs', '.yaml', '.yml', '.json'}


def repository_files() -> list[Path]:
    result = subprocess.run(
        ['git', 'ls-files', '--cached', '--others', '--exclude-standard', '-z'], cwd=ROOT, check=True, capture_output=True,
    )
    return [ROOT / item for item in result.stdout.decode().split('\0') if item]


def main() -> int:
    failures: list[str] = []
    for path in repository_files():
        if path.suffix.lower() not in TEXT_SUFFIXES or not path.is_file():
            continue
        text = path.read_text(encoding='utf-8', errors='replace')
        if any(pattern.search(text) for pattern in FORBIDDEN):
            failures.append(f'{path.relative_to(ROOT)} contains a local path or corpus marker')
    if failures:
        print('\n'.join(failures), file=sys.stderr)
        return 1
    print('repository hygiene ok')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
