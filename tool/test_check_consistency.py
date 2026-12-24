import contextlib
import io
import json
import re
import sys
import unittest
from unittest.mock import patch
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import check_consistency


class ConsistencyTests(unittest.TestCase):
    def test_current_release_is_consistent(self):
        self.assertEqual(len(set(check_consistency.version_values().values())), 1)
        self.assertEqual(check_consistency.font_assets(), set())

    def test_one_sided_font_drift(self):
        original = check_consistency.read
        for file in ("pubspec.yaml", "desktop_data.dart"):
            def change(path):
                text = original(path)
                return text.replace("songti.otf", "heiti.otf") if path.endswith(file) else text
            with patch.object(check_consistency, "read", side_effect=change):
                self.assertTrue(any(file in issue for issue in check_consistency.font_assets()))

    def test_release_tag_drift_fails(self):
        original = check_consistency.read
        def change(path):
            text = original(path)
            return text.replace("/releases/tag/v", "/releases/tag/v9") if path == "version.json" else text

        with patch.object(check_consistency, "read", side_effect=change), \
                contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(check_consistency.main(), 1)

    def test_main_reports_success(self):
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            self.assertEqual(check_consistency.main(), 0)
        self.assertIn("consistency ok", output.getvalue())

    def test_readme_body_version_drift_fails(self):
        original = check_consistency.read
        current = re.search(
            r"当前版本\s*\*\*(\d+\.\d+\.\d+)\*\*", original("README.md")
        ).group(1)
        drift = "2.0.4" if current != "2.0.4" else "2.0.5"

        def change(path):
            text = original(path)
            return text.replace(f"当前版本 **{current}**", f"当前版本 **{drift}**") if path == "README.md" else text

        with patch.object(check_consistency, "read", side_effect=change), \
                contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(check_consistency.main(), 1)

    def test_android_version_facts_stay_in_sync(self):
        self.assertEqual(check_consistency.android_version_facts(), [])
        original = check_consistency.read
        current = re.search(
            r"^version:\s*(\d+\.\d+\.\d+)\+",
            original("apps/android/pubspec.yaml"),
            re.M,
        ).group(1)

        def change(path):
            text = original(path)
            if path == "android-version.json":
                return text.replace(f'"version": "{current}"', '"version": "9.9.9"', 1)
            return text

        with patch.object(check_consistency, "read", side_effect=change):
            issues = check_consistency.android_version_facts()
            self.assertTrue(any("android-version.json" in issue for issue in issues), issues)

        desktop_url = json.loads(original("version.json"))["url"]

        def change_url(path):
            text = original(path)
            if path == "android-version.json":
                return text.replace(desktop_url, desktop_url.replace("/tag/", "/tag/old-"), 1)
            return text

        with patch.object(check_consistency, "read", side_effect=change_url):
            issues = check_consistency.android_version_facts()
            self.assertTrue(any("合并 Release" in issue for issue in issues), issues)

    def test_android_license_assets_stay_in_sync(self):
        self.assertEqual(check_consistency.android_license_assets(), [])
        original = check_consistency.read

        def change(path):
            text = original(path)
            if path == "apps/android/pubspec.yaml":
                return text.replace("assets/licenses/", "")
            return text

        with patch.object(check_consistency, "read", side_effect=change):
            issues = check_consistency.android_license_assets()
            self.assertTrue(any("pubspec.yaml" in issue for issue in issues), issues)

    def test_android_font_and_queries_facts_stay_in_sync(self):
        self.assertEqual(check_consistency.android_font_license_facts(), [])
        self.assertEqual(check_consistency.android_queries_facts(), [])
        self.assertEqual(
            check_consistency.license_copy_errors("LICENSE", b"a\n", b"a\n"), []
        )
        self.assertTrue(
            check_consistency.license_copy_errors("LICENSE", b"a\n", b"a\r\n")
        )
        self.assertTrue(
            check_consistency.license_copy_errors("LICENSE", b"a\r\n", b"a\r\n")
        )
        self.assertTrue(
            check_consistency.license_copy_errors("LICENSE", b"a\n", b"b\n")
        )

        original = check_consistency.read

        def drop_kaiti_notice(path):
            text = original(path)
            if path.endswith("ANDROID_NOTICES.md"):
                return text.replace("assets/fonts/kaiti.ttf", "assets/fonts/removed.ttf")
            return text

        with patch.object(check_consistency, "read", side_effect=drop_kaiti_notice):
            issues = check_consistency.android_font_license_facts()
            self.assertTrue(any("kaiti.ttf" in issue for issue in issues), issues)

        def break_ofl_hash(path):
            text = original(path)
            if path.endswith("assets/fonts/OFL.txt"):
                return text.replace(
                    "6b9120e980b334fb73373f2622e64d21aea6c8665f669af948473c7102ae42c9",
                    "0" * 64,
                )
            return text

        with patch.object(check_consistency, "read", side_effect=break_ofl_hash):
            issues = check_consistency.android_font_license_facts()
            self.assertTrue(any("kaiti.ttf" in issue for issue in issues), issues)

        def drop_kfx_query(path):
            text = original(path)
            if path.endswith("AndroidManifest.xml"):
                return text.replace('android:mimeType="application/x-kfx"', 'android:mimeType="text/plain"')
            return text

        with patch.object(check_consistency, "read", side_effect=drop_kfx_query):
            issues = check_consistency.android_queries_facts()
            self.assertTrue(any("application/x-kfx" in issue for issue in issues), issues)

    def test_repository_facts_catch_api_license_and_changelog_drift(self):
        for path, old, new, expected in [
            ("crates/engine/src/lib.rs", "assert_eq!(ENGINE_API_VERSION, 8);",
             "assert_eq!(ENGINE_API_VERSION, 9);", "ENGINE_API_VERSION"),
            ("README.md", "## 许可证与版权", "## 版权说明", "许可证与版权"),
            ("CHANGELOG.md", "## [2.0.9]", "## [2.0.4]", "CHANGELOG.md"),
        ]:
            original = check_consistency.read

            def change(p, old=old, new=new, target=path):
                text = original(p)
                return text.replace(old, new, 1) if p == target else text

            with patch.object(check_consistency, "read", side_effect=change):
                issues = check_consistency.repository_facts("2.0.9")
                self.assertTrue(any(expected in issue for issue in issues), (path, issues))

    def test_windows_icon_facts_stay_in_sync(self):
        self.assertEqual(check_consistency.windows_icon_facts(), [])
        self.assertEqual(check_consistency.ico_frame_sizes(b""), set())
        self.assertEqual(check_consistency.ico_frame_sizes(b"\0\0\2\0\1\0"), set())
        original = check_consistency.read
        for target, old, new, expected in [
            ("apps/desktop/windows/runner/Runner.rc",
             r"resources\\app_icon.ico", r"resources\\app_icon_119.ico", "Runner.rc"),
            ("apps/desktop/windows/runner/win32_window.cpp",
             "WM_GETICON", "WM_UNKNOWN_ICON", "WM_GETICON"),
        ]:
            def change(path, old=old, new=new, target=target):
                text = original(path)
                return text.replace(old, new, 1) if path == target else text

            with patch.object(check_consistency, "read", side_effect=change):
                issues = check_consistency.windows_icon_facts()
                self.assertTrue(any(expected in issue for issue in issues), (target, issues))


if __name__ == "__main__":
    unittest.main()
