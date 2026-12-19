"""Documentation fact checks over a minimal synthetic repository."""
from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_doc_facts


def build(root: Path) -> None:
    (root / "docs").mkdir()
    (root / "tool").mkdir()
    (root / "crates/engine/src").mkdir(parents=True)
    (root / "version.json").write_text(json.dumps({
        "version": "2.0.5", "date": "2026-12-19",
        "url": "https://github.com/moxingyuan88/jingshuge/releases/tag/v2.0.5",
    }), encoding="utf-8")
    (root / "crates/engine/src/lib.rs").write_text(
        "pub const ENGINE_API_VERSION: u32 = 8;\n", encoding="utf-8"
    )
    (root / "docs/guide.md").write_text("# 指南\n\n正文。\n", encoding="utf-8")
    (root / "tool/README.md").write_text("# 工具\n", encoding="utf-8")
    (root / "README.md").write_text(
        "# 项目\n\n<!-- docs-index:start -->\n- [指南](docs/guide.md)\n"
        "<!-- docs-index:end -->\n", encoding="utf-8"
    )


class DocFactTests(unittest.TestCase):
    def check_with(self, extra: str) -> list[str]:
        parent = Path(self.enterContext(tempfile.TemporaryDirectory(prefix="docfacts-")))
        build(parent)
        readme = parent / "README.md"
        readme.write_text(readme.read_text(encoding="utf-8") + extra, encoding="utf-8")
        return check_doc_facts.check(parent)

    def test_clean_fixture_passes(self):
        self.assertEqual(self.check_with("\n正常说明。\n"), [])

    def test_external_handover_directory_reference_is_rejected(self):
        failures = self.check_with("\n正式包见交接目录 Releases/2.0.5/。\n")
        self.assertTrue(any("仓库外交接目录引用" in item for item in failures), failures)

    def test_stale_dual_package_and_dead_switch_are_rejected(self):
        for text in ("\n运行 tool\\package_windows.ps1 -WithCliOnly 打包。\n",
                     "\n默认生成两种便携 ZIP。\n"):
            with self.subTest(text=text.strip()):
                failures = self.check_with(text)
                self.assertTrue(any("过期双包或死参数描述" in item for item in failures), failures)

    def test_api_version_reference_must_match_engine(self):
        failures = self.check_with("\n桥接接口 v7。\n")
        self.assertTrue(any("接口版本不同步" in item for item in failures), failures)


if __name__ == "__main__":
    unittest.main()
