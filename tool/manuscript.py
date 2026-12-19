"""Local catalogue alignment and opt-in manuscript transformations."""
from __future__ import annotations

import argparse
import ctypes
import json
import os
import re
import subprocess
import unicodedata
from collections import defaultdict, deque
from pathlib import Path

DIGITS = "零一二三四五六七八九"
UNITS = {"十": 10, "百": 100, "千": 1000, "万": 10000}
HEADING = re.compile(r"^(?:第\s*([零〇一二三四五六七八九十百千万两\d]+)\s*[章回节话]|(\d+)(?=$|[\s.:、]))[\s.:、-]*")
NOTE = re.compile(r"([①-⑳㉑-㉟])(?:（([^（）\r\n]{1,512})）|\(([^()\r\n]{1,512})\))")


def number(raw: str) -> int:
    raw = raw.replace("〇", "零").replace("两", "二")
    if not any(c in UNITS for c in raw):
        return int("".join(str(DIGITS.index(c)) if c in DIGITS else c for c in raw))
    total = block = current = 0
    for c in raw:
        if c == "万":
            total += (block + current or 1) * 10000
            block = current = 0
        elif c in UNITS:
            block += (current or 1) * UNITS[c]
            current = 0
        else:
            current = current * 10 + (DIGITS.index(c) if c in DIGITS else int(c))
    return total + block + current


def normalize(title: str, index: int | None = None) -> tuple[int | None, str]:
    title = unicodedata.normalize("NFKC", title.strip()).casefold()
    match = HEADING.match(title)
    if match:
        if index is None:
            index = number(match[1] or match[2])
        title = title[match.end():]
    return index, "".join(title.split())


def compare(volumes: list, catalogue: list[str]) -> dict:
    """Consume each physical chapter at most once, including repeated numbers."""
    candidates = defaultdict(deque)
    numbers = defaultdict(deque)
    lines = set()
    for volume in volumes:
        for chapter in volume["chapters"]:
            key = normalize(chapter["title"], chapter["number"])
            line = chapter["heading_line"]
            candidates[key].append(line)
            numbers[key[0]].append(line)
            lines.add(line)
    missing, matched, renamed = [], [], []
    for i, title in enumerate(catalogue, 1):
        key = normalize(title)
        group = candidates[key]
        while group and group[0] not in lines:
            group.popleft()
        if not group and key[0] is not None:
            group = numbers[key[0]]
            while group and group[0] not in lines:
                group.popleft()
            if group and key[1]:
                renamed.append(i)
        if group:
            line = group.popleft()
            lines.remove(line)
            matched.append({"catalogue_index": i, "line": line})
        else:
            missing.append(i)
    return {"matches": matched, "missing_indices": missing, "extra_lines": sorted(lines),
            "different_title_indices": renamed}


def convert(text: str, script: str) -> str:
    if os.name != "nt":
        raise ValueError("简繁转换需要 Windows 系统语言服务")
    fn = ctypes.WinDLL("kernel32", use_last_error=True).LCMapStringEx
    fn.argtypes = [ctypes.c_wchar_p, ctypes.c_uint, ctypes.c_wchar_p, ctypes.c_int,
                   ctypes.c_wchar_p, ctypes.c_int, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_ssize_t]
    mode = {"simplified": 0x02000000, "traditional": 0x04000000}[script]
    units = len(text.encode("utf-16-le")) // 2
    if not units:
        return ""
    length = fn("zh-CN", mode, text, units, None, 0, None, None, 0)
    dest = ctypes.create_unicode_buffer(length)
    if not length or fn("zh-CN", mode, text, units, dest, length, None, None, 0) != length:
        raise ctypes.WinError(ctypes.get_last_error())
    return ctypes.string_at(dest, length * 2).decode("utf-16-le")


def endnotes(section: str) -> str:
    heading, sep, body = section.partition("\n")
    if not sep:
        return section
    matches = list(NOTE.finditer(body))
    if not matches:
        return section
    marks = [m[1] for m in matches]
    # Never move ambiguous, repeated or out-of-order circles.
    if marks != list("①②③④⑤⑥⑦⑧⑨⑩⑪⑫⑬⑭⑮⑯⑰⑱⑲⑳㉑㉒㉓㉔㉕㉖㉗㉘㉙㉚㉛㉜㉝㉞㉟"[:len(marks)]) or any(body.count(m) != 1 for m in marks):
        return section
    eol = "\r\n" if heading.endswith("\r") else "\n"
    notes = eol.join(m[1] + (m[2] or m[3]) for m in matches)
    new = heading + sep + NOTE.sub(r"\1", body)
    return new + ("" if new.endswith("\n") else eol) + notes + (eol if section.endswith("\n") else "")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=Path)
    parser.add_argument("--cli", type=Path, required=True)
    parser.add_argument("--catalogue", type=Path)
    parser.add_argument("--script", choices=("simplified", "traditional"))
    parser.add_argument("--endnotes", action="store_true")
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()
    if bool(args.script or args.endnotes) != bool(args.out) or not (args.catalogue or args.out):
        parser.error("目录对照使用 --catalogue，文本转换需要 --out 和 --script 或 --endnotes")
    try:
        cli = str(args.cli.resolve())
        original = args.input.read_bytes() if args.out else None
        result = subprocess.run([cli, "structure", "--json", "--titles", "--", str(args.input)],
                                capture_output=True, check=True)
        data = json.loads(result.stdout)["results"][0]["result"]
        if args.catalogue:
            titles = [s.strip() for s in args.catalogue.read_text(encoding="utf-8-sig").splitlines() if s.strip()]
            print(json.dumps(compare(data["volumes"], titles)))
        if args.out:
            if args.out.suffix.lower() != ".txt":
                raise ValueError("转换输出必须是新 TXT 文件")
            if args.input.read_bytes() != original:
                raise ValueError("文本快照已改变")
            raw = original.decode("utf-8-sig").encode("utf-8")
            if len(raw) != data["book"]["decoded_utf8_bytes"]:
                raise ValueError("文本快照已改变")
            if args.endnotes:
                pieces, pos = [], 0
                for vol in data["book"]["volumes"]:
                    for ch in vol["chapters"]:
                        span = ch["source"]
                        start, end = span["start_byte"], span["end_byte_exclusive"]
                        pieces.extend([raw[pos:start].decode(), endnotes(raw[start:end].decode())])
                        pos = end
                pieces.append(raw[pos:].decode())
                text = "".join(pieces)
            else:
                text = raw.decode()
            if args.script:
                text = convert(text, args.script)
            with args.out.open("xb") as output:
                output.write(text.encode())
    except (OSError, ValueError, subprocess.CalledProcessError):
        parser.error("无法完成操作，请确认目录及书稿为 UTF-8、输出不存在，且 CLI 可用")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
