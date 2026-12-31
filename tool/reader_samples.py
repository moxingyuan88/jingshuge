"""Build synthetic reader fixtures and check their structure before device review."""
from __future__ import annotations

import argparse
import csv
import json
import struct
import subprocess
import zipfile
import zlib
from pathlib import Path
from xml.etree import ElementTree as ET

from epub_mobile_preview import render

ROOT = Path(__file__).resolve().parents[1]


def cover() -> bytes:
    def chunk(tag, body):
        return struct.pack(">I", len(body)) + tag + body + struct.pack(">I", zlib.crc32(tag + body))
    header = struct.pack(">IIBBBBB", 480, 720, 8, 2, 0, 0, 0)
    rows = bytearray()
    for y in range(720):
        rows.append(0)
        for x in range(480):
            color = (247, 239, 214)
            if (x-315)**2 + (y-230)**2 < 72**2:
                color = (192, 70, 49)
            for n, shade in enumerate([(125, 158, 150), (64, 119, 116), (25, 74, 82)]):
                if y > 310 + n*112 + abs((x + 125*n) % 510 - 255)*0.56:
                    color = shade
            rows.extend(color)
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")


def build(cli: Path, dest: Path, kindle: bool, epubcheck: Path | None = None) -> None:
    dest.mkdir(parents=True, exist_ok=False)

    def run(*args):
        result = subprocess.run([str(cli.resolve()), *args], capture_output=True)
        if result.returncode:
            raise RuntimeError(result.stdout.decode("utf-8", "replace") + result.stderr.decode("utf-8", "replace"))
        return json.loads(result.stdout)

    path = dest / "sample.txt"
    lines = ["书名：山海试排", "作者：合成样书组", ""]
    headings = []
    for i, title in enumerate(["晓色", "渡口", "山路", "归云", "暮潮", "灯火"], 1):
        headings.append({"line": len(lines)+1, "title": title})
        lines.extend([title, "海风沿着石阶吹来，檐下的风铃轻响。①", "船夫把一支竹篙递给孩子，",
                      "又回头看了一眼河面。", "", "　　春风吹绿柳，", "　　细雨润新芽。",
                      "　　远山含暮色，", "　　归鸟入云霞。", "①此处用来检查章末注文的字号和缩进。"])
        if i != 6:
            lines.append("--------")
    path.write_text("\n".join(lines), encoding="utf-8")
    (dest / "cover.png").write_bytes(cover())
    fingerprint = run("review", "--json", str(path))["results"][0]["result"]["fingerprint"]
    for style in ("standard", "no-indent", "preserve"):
        layout = {"reader_layout": style, "first_line_indent_tenths": 20, "toc_page": True,
                  "refresh_identifier": style == "no-indent", "merge_lines": style == "no-indent",
                  "group_size": 2 if style == "standard" else 0, "chapter_links": True,
                  "custom_css": "p.note { color: #486464; }"}
        if style == "standard":
            layout.update(font_file=str(ROOT / "apps/desktop/assets/fonts/songti.otf"), font_name="净书阁宋体")
        plan = {"schema_version": 1, "title": "山海试排 · " + style, "author": "合成样书组",
                "metadata": {"series": "山海 & 试排", "series_index": 1, "date": "2026-12-19",
                             "identifier": "urn:jsg:sample:" + style},
                "cover": "cover.png", "chapters": headings, "layout": layout,
                "volume_starts": [{"chapter_index": 0, "name": "上卷"}, {"chapter_index": 3, "name": "下卷"}]}
        plan_path = dest / (style + ".json")
        plan_path.write_text(json.dumps(plan, ensure_ascii=False, indent=2), encoding="utf-8")
        for ext in (["epub", "azw3", "kfx"] if kindle and style == "standard" else ["epub"]):
            output = dest / f"{style}.{ext}"
            response = run("export", "--json", "--plan", str(plan_path), "--out", str(output),
                           "--fingerprint", fingerprint, str(path))
            receipt = response["results"][0]["result"]
            if receipt["chapters"] != 6 or receipt["volumes"] != 2 or not receipt["applied"]:
                raise ValueError("合成样书章节、分卷或清理结果不符")
            if ext != "epub":
                continue
            audit = run("verify", "--json", str(output))["results"][0]
            if not audit["valid"] or audit["chapters"] != 6 or (style != "preserve" and audit["volumes"] != 2) or audit["leftovers"]:
                raise ValueError(audit)
            if len(audit["checks"]) != 14 or set(audit["checks"].values()) != {"通过"}:
                raise ValueError(audit["checks"])
            if epubcheck:
                subprocess.run(["java", "-jar", str(epubcheck), str(output)], check=True, timeout=120)
            with zipfile.ZipFile(output) as book:
                opf = book.read("EPUB/package.opf").decode()
                if not all(v in opf for v in ("2026-12-19", "山海 &amp; 试排", "cover-image", "calibre:series_index")):
                    raise ValueError("缺少合成元数据")
                nav = ET.fromstring(book.read("EPUB/nav.xhtml"))
                for link in nav.findall(".//{*}a"):
                    resource, anchor = link.get("href").split("#")
                    page = ET.fromstring(book.read("EPUB/" + resource))
                    if not any(n.get("id") == anchor for n in page.iter()):
                        raise ValueError("目录锚点丢失")
            render(output, dest / (style + ".html"), 375)
    with (dest / "验收记录.csv").open("x", encoding="utf-8-sig", newline="") as file:
        writer = csv.writer(file)
        writer.writerow("阅读器,样书,设备,系统,应用版本,导入方式,封面,元数据,卷章,跳转,对齐,缩进,字体,注释,缓存,深色模式,截图,结果".split(","))
        for reader in (
            "微信读书",
            "掌阅",
            "QQ阅读",
            "多看阅读",
            "咪咕阅读",
            "Readest",
            "Kobo",
            "Kindle",
            "Apple Books",
            "静读天下",
            "Calibre",
        ):
            if reader == "Kindle" and not kindle:
                continue
            for name in (["standard.azw3", "standard.kfx"] if reader == "Kindle" else ["standard.epub", "no-indent.epub", "preserve.epub"]):
                writer.writerow([reader, name] + [""]*15 + ["待实机验收"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cli", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--kindle", action="store_true")
    parser.add_argument("--epubcheck", type=Path, help="用本机 EPUBCheck JAR 复验每本 EPUB")
    options = parser.parse_args()
    build(options.cli, options.output, options.kindle, options.epubcheck)
