#!/usr/bin/env python3
"""Create a narrow, standalone HTML preview from an EPUB."""

from __future__ import annotations

import argparse
import hashlib
import html
import posixpath
import zipfile
from pathlib import Path
from xml.etree import ElementTree as ET


NS_OPF = "http://www.idpf.org/2007/opf"


def local_name(tag: str) -> str:
    return tag.rsplit("}", 1)[-1]


def resolve(base: str, href: str) -> str:
    return posixpath.normpath(posixpath.join(posixpath.dirname(base), href))


def target_id(path: str) -> str:
    return "page-" + hashlib.sha256(path.encode()).hexdigest()[:20]


def body_html(source: bytes, path: str = "") -> str:
    root = ET.fromstring(source)
    body = next((node for node in root.iter() if local_name(node.tag) == "body"), None)
    if body is None:
        raise ValueError("XHTML 缺少 body")

    def visit(node, depth=0):
        if depth > 128:
            raise ValueError("XHTML 嵌套过深")
        tag = local_name(node.tag)
        if tag in {"script", "style", "template", "iframe", "object"}:
            return ""
        if tag == "br":
            return "<br>"
        content = html.escape(node.text or "") + "".join(
            visit(child, depth+1) + html.escape(child.tail or "") for child in node
        )
        attrs = ""
        if node.get("id"):
            attrs = f' id="{target_id(path + "#" + node.get("id"))}"'
        if tag == "a" and node.get("href"):
            file, sep, anchor = node.get("href").partition("#")
            dest = resolve(path, file) if file else path
            attrs += f' href="#{target_id(dest + sep + anchor)}"'
        if tag in {"h1", "h2", "h3", "h4"}:
            tag = "h2"
        elif tag == "p":
            style = node.get("class")
            if style in ("verse", "note"):
                attrs += f' class="{style}"'
            elif "white-space:normal" in node.get("style", ""):
                attrs += ' class="normal"'
        elif tag not in {"li", "ol", "ul", "blockquote", "a", "em", "strong", "div", "section", "nav"}:
            if not attrs:
                return content
            tag = "div" if tag == "body" else "span"
        return f"<{tag}{attrs}>{content}</{tag}>"

    return f'<section id="{target_id(path)}">{visit(body)}</section>'


def render(epub: Path, output: Path, width: int) -> None:
    with zipfile.ZipFile(epub) as archive:
        if len(archive.infolist()) > 20000 or sum(i.file_size for i in archive.infolist()) > 256*1024*1024:
            raise ValueError("EPUB 解压预算超限")
        container = ET.fromstring(archive.read("META-INF/container.xml"))
        rootfile = next(
            node
            for node in container.iter()
            if local_name(node.tag) == "rootfile"
            and node.get("media-type") == "application/oebps-package+xml"
        )
        opf_path = rootfile.attrib["full-path"]
        opf = ET.fromstring(archive.read(opf_path))
        manifest: dict[str, tuple[str, str]] = {}
        for item in opf.iter(f"{{{NS_OPF}}}item"):
            manifest[item.attrib["id"]] = (
                resolve(opf_path, item.attrib["href"]),
                item.attrib.get("media-type", ""),
            )
        pages: list[str] = []
        nav_path = next((manifest[item.attrib["id"]][0] for item in opf.iter(f"{{{NS_OPF}}}item")
                         if "nav" in item.get("properties", "").split()), None)
        spine = next(node for node in opf.iter(f"{{{NS_OPF}}}spine"))
        seen = set()
        for itemref in spine:
            if local_name(itemref.tag) != "itemref":
                continue
            item = manifest.get(itemref.attrib.get("idref", ""))
            if item is None or ("xhtml" not in item[1] and item[1] != "text/html"):
                continue
            if item[0] not in seen and itemref.get("linear") != "no":
                seen.add(item[0])
                pages.append(body_html(archive.read(item[0]), item[0]))

        if nav_path and nav_path not in seen:
            # The generated chapter links point to the EPUB navigation document.
            if any(target_id(nav_path + "#toc") in page for page in pages):
                toc = next((page for page in pages if "<nav" in page), None)
                if toc:
                    index = pages.index(toc)
                    pages[index] = f'<div id="{target_id(nav_path + "#toc")}">{toc}</div>'
                else:
                    pages.insert(0, body_html(archive.read(nav_path), nav_path))
    content = "\n<hr>\n".join(page for page in pages if page)
    document = f"""<!doctype html>
<html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>EPUB 手机宽度预览</title>
<style>
  :root {{ color-scheme: light dark; }}
  body {{ width: min(100%, {width}px); margin: 0 auto; padding: 16px;
          font-family: serif; line-height: 1.75; box-sizing: border-box; }}
  h2 {{ text-align: center; font-size: 1.25em; margin: 1.6em 0 .8em; }}
  p {{ text-align: justify; margin: .7em 0; white-space: pre-wrap; }}
  .normal {{ white-space: normal; }}
  .verse {{ text-align: center; font-style: italic; }}
  .note {{ font-size: .9em; margin-left: 1em; }}
  ol {{ padding-left: 1.5em; }}
  a {{ color: inherit; }}
  hr {{ margin: 2em 0; opacity: .4; }}
</style></head><body>
<h1>EPUB 手机宽度预览</h1>
{content}
</body></html>
"""
    with output.open("x", encoding="utf-8", newline="\n") as stream:
        stream.write(document)


def main() -> int:
    parser = argparse.ArgumentParser(description="生成 EPUB 窄屏 HTML 预览")
    parser.add_argument("epub", type=Path)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--width", type=int, default=390)
    args = parser.parse_args()
    if not 240 <= args.width <= 1200:
        parser.error("--width 必须在 240 到 1200 之间")
    try:
        render(args.epub, args.output, args.width)
    except (OSError, KeyError, ET.ParseError, StopIteration, ValueError, zipfile.BadZipFile) as error:
        parser.error(str(error))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
