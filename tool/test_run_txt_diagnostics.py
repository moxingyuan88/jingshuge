"""Synthetic tests for anonymous, read-only TXT diagnostics.

Run with
    python -B -m unittest discover -s tool -p test_run_txt_diagnostics.py -v
All sources and reports are created inside TemporaryDirectory instances.
"""
from __future__ import annotations

import contextlib
import copy
import hashlib
import importlib.util
import io
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest import mock


SPEC = importlib.util.spec_from_file_location(
    "txt_diagnostics_under_test", Path(__file__).with_name("run_txt_diagnostics.py"),
)
assert SPEC is not None and SPEC.loader is not None
DIAGNOSTICS = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(DIAGNOSTICS)


class TxtDiagnosticsTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary = tempfile.TemporaryDirectory(prefix="jingshuge-txt-diagnostic-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.dataset = self.root / "private_dataset"
        self.dataset.mkdir()
        self.output = self.root / "anonymous_output"
        self.cli = self.root / "synthetic CLI.exe"
        self.cli.write_bytes(b"synthetic placeholder, never executed")
        self.calls: list[list[str]] = []

    def book(self, number: int, contents: str | bytes | None = None, *, nested: bool = False) -> Path:
        parent = self.dataset / "private_category" if nested else self.dataset
        parent.mkdir(exist_ok=True)
        path = parent / f"{number:03d}_private_title private_author.TXT"
        if contents is None:
            contents = "第一章 private_heading\nprivate_body\n"
        path.write_bytes(contents.encode("utf-8") if isinstance(contents, str) else contents)
        return path

    def protocol(self, arguments: list[str]) -> dict:
        self.assertEqual(arguments[:6], [str(self.cli.resolve()), "inspect", "--json", "--preview", "0", "--"])
        results = []
        for value in arguments[6:]:
            path = Path(value)
            raw = path.read_bytes()
            text = raw.decode("utf-8")
            strict = sum(line.startswith("第") for line in text.splitlines())
            results.append({"path": str(path), "result": {
                "schema_version": 1, "stage": "line_candidates_only", "encoding": "utf8",
                "input_bytes": len(raw), "decoded_characters": len(text),
                "total_lines": len(text.splitlines()), "nul_character_count": text.count("\0"),
                "strict_candidate_count": strict, "loose_candidate_count": strict,
                "loose_only_candidate_count": 0, "preview_limit": 0,
                "preview_truncated": strict > 0, "preview": [],
            }})
        return {"schema_version": 1, "stage": "line_candidates_only", "results": results}

    def completed(self, arguments: list[str], document: dict, returncode: int | None = None, stderr: bytes = b""):
        if returncode is None:
            returncode = int(any("error" in item for item in document["results"]))
        return subprocess.CompletedProcess(arguments, returncode, json.dumps(document).encode("utf-8"), stderr)

    def runner(self, arguments: list[str]):
        self.calls.append(list(arguments))
        return self.completed(arguments, self.protocol(arguments))

    def run_tool(self, count: int, *, runner=None, output=None, **options):
        return DIAGNOSTICS.run_diagnostics(
            self.cli, self.dataset, self.output if output is None else output,
            expected_count=count, runner=self.runner if runner is None else runner, **options,
        )

    def results(self) -> list[dict]:
        return json.loads((self.output / "results.json").read_text(encoding="utf-8"))["results"]

    def assert_anonymous(self) -> None:
        for path in self.output.iterdir():
            text = path.read_text(encoding="utf-8")
            for private in ["private_title", "private_author", "private_heading", "private_body", "private_dataset", "private_category", str(self.root)]:
                self.assertNotIn(private, text)
            document = json.loads(text)

            def check_keys(value):
                if isinstance(value, dict):
                    self.assertFalse({"path", "title", "body", "author", "raw", "preview"} & value.keys())
                    for child in value.values():
                        check_keys(child)
                elif isinstance(value, list):
                    for child in value:
                        check_keys(child)

            check_keys(document)

    def test_recursive_success_hashes_and_anonymous_statistics(self):
        first = self.book(1)
        second = self.book(2, "第一章 private_heading\nprivate_body\0\0\n", nested=True)
        (self.dataset / "ignored.json").write_text('{"title":"private_title"}', encoding="utf-8")
        before = {path: path.read_bytes() for path in (first, second)}
        summary = self.run_tool(2)
        self.assertEqual(summary["succeeded"], 2)
        self.assertEqual(summary["failed"], 0)
        self.assertEqual(summary["input_sha256_unchanged"], 2)
        self.assertEqual(summary["totals"]["nul_character_count"], 2)
        self.assertEqual(summary["encoding_counts"]["utf8"], 2)
        self.assertEqual(len(self.calls), 1)
        results = self.results()
        self.assertEqual([item["sample_id"] for item in results], ["001", "002"])
        for path, item in zip((first, second), results, strict=True):
            digest = hashlib.sha256(before[path]).hexdigest()
            self.assertEqual(item["sha256_before"], digest)
            self.assertEqual(item["sha256_after"], digest)
            self.assertEqual(item["input_bytes_before"], len(before[path]))
            self.assertTrue(item["input_unchanged"])
            self.assertEqual(path.read_bytes(), before[path])
        self.assert_anonymous()

    def test_single_book_error_is_structured_and_other_books_succeed(self):
        self.book(1)
        self.book(2)

        def runner(arguments):
            document = self.protocol(arguments)
            document["results"][0] = {"path": arguments[6], "error": {"code": "decode_failed", "encoding": "utf8_bom"}}
            return self.completed(arguments, document)

        summary = self.run_tool(2, runner=runner)
        self.assertEqual((summary["succeeded"], summary["failed"]), (1, 1))
        self.assertEqual(summary["input_sha256_unchanged"], 2)
        self.assertEqual(self.results()[0]["error"], {"code": "decode_failed", "encoding": "utf8_bom"})
        self.assert_anonymous()

    def test_malformed_protocols_are_rejected_without_persisting_payloads(self):
        self.book(1)
        self.book(2)

        def mutate(field, value):
            def change(document):
                document[field] = value
            return change

        changes = [
            mutate("schema_version", 2), mutate("schema_version", True),
            mutate("stage", "final_chapters"), mutate("results", []),
            lambda document: document["results"].reverse(),
            lambda document: document["results"][0].update(path="private_title"),
            lambda document: document["results"][0].update(error={"code": "not_a_regular_file"}),
            lambda document: document["results"][0]["result"].pop("stage"),
            lambda document: document["results"][0]["result"].update(schema_version=2),
            lambda document: document["results"][0]["result"].update(encoding="private_title"),
            lambda document: document["results"][0]["result"].update(strict_candidate_count=-1),
            lambda document: document["results"][0]["result"].update(strict_candidate_count=True),
            lambda document: document["results"][0]["result"].update(strict_candidate_count=2**64),
            lambda document: document["results"][0]["result"].update(loose_only_candidate_count=1),
            lambda document: document["results"][0]["result"].update(total_lines=0),
            lambda document: document["results"][0]["result"].update(input_bytes=0),
            lambda document: document["results"][0]["result"].update(nul_character_count=99999),
            lambda document: document["results"][0]["result"].update(preview_limit=1),
            lambda document: document["results"][0]["result"].update(preview_limit=False),
            lambda document: document["results"][0]["result"].update(preview_truncated=False),
            lambda document: document["results"][0]["result"].update(preview={}),
        ]
        for index, change in enumerate(changes):
            with self.subTest(index=index):
                def runner(arguments):
                    document = self.protocol(arguments)
                    change(document)
                    return self.completed(arguments, document, returncode=0)
                summary = self.run_tool(2, runner=runner)
                self.assertEqual(summary["failed"], 2)
                self.assertTrue(all(item["error"]["code"] == "cli_protocol_invalid" for item in self.results()))
                self.assert_anonymous()

    def test_body_and_title_fields_at_every_protocol_level_are_rejected(self):
        self.book(1)
        changes = [
            lambda document: document.update(title="private_title"),
            lambda document: document.update(body="private_body"),
            lambda document: document["results"][0].update(author="private_author"),
            lambda document: document["results"][0]["result"].update(title="private_heading"),
            lambda document: document["results"][0]["result"].update(body="private_body"),
            lambda document: document["results"][0]["result"].update(preview=[{"title": "private_heading"}]),
        ]
        for index, change in enumerate(changes):
            with self.subTest(index=index):
                def runner(arguments):
                    document = self.protocol(arguments)
                    change(document)
                    return self.completed(arguments, document)
                self.assertEqual(self.run_tool(1, runner=runner)["failed"], 1)
                self.assert_anonymous()

    def test_invalid_errors_cannot_smuggle_free_text(self):
        self.book(1)
        errors = [
            {"code": "decode_failed", "encoding": "utf8", "message": "private_body"},
            {"code": "private_title"},
            {"code": "read_failed", "operation": "private_body", "kind": "not_found"},
            {"code": "read_failed", "operation": "open", "kind": "private_author"},
            {"code": "file_too_large", "limit_bytes": 9, "observed_bytes": 1},
            {"code": "not_a_regular_file", "title": "private_title"},
        ]
        for error in errors:
            with self.subTest(error=error):
                def runner(arguments):
                    document = self.protocol(arguments)
                    document["results"][0] = {"path": arguments[6], "error": error}
                    return self.completed(arguments, document)
                self.assertEqual(self.run_tool(1, runner=runner)["failed"], 1)
                self.assertEqual(self.results()[0]["error"]["code"], "cli_protocol_invalid")
                self.assert_anonymous()

    def test_all_defined_engine_error_shapes_are_preserved(self):
        self.book(1)
        errors = [
            {"code": "unsupported_extension"}, {"code": "not_a_regular_file"},
            {"code": "file_too_large", "limit_bytes": 1, "observed_bytes": 2},
            {"code": "read_failed", "operation": "open", "kind": "permission_denied"},
            {"code": "decode_failed", "encoding": "gb18030"},
        ]
        for error in errors:
            with self.subTest(error=error):
                def runner(arguments):
                    document = self.protocol(arguments)
                    document["results"][0] = {"path": arguments[6], "error": error}
                    return self.completed(arguments, document)
                self.assertEqual(self.run_tool(1, runner=runner)["failed"], 1)
                self.assertEqual(self.results()[0]["error"], error)

    def test_invalid_json_duplicate_keys_stderr_and_exit_codes_are_rejected(self):
        self.book(1)
        for payload in (b"private_body", b'{"schema_version":1,"schema_version":1}', b'{"schema_version":NaN}', b"\xff"):
            with self.subTest(payload=payload):
                runner = lambda arguments: subprocess.CompletedProcess(arguments, 0, payload, b"")
                self.assertEqual(self.run_tool(1, runner=runner)["failed"], 1)
                self.assert_anonymous()
        for code, stderr in ((2, b"private_title"), (1, b""), (0, b"private_body")):
            with self.subTest(code=code, stderr=stderr):
                runner = lambda arguments: self.completed(arguments, self.protocol(arguments), code, stderr)
                self.assertEqual(self.run_tool(1, runner=runner)["failed"], 1)
                self.assert_anonymous()

    def test_input_changes_are_detected_even_when_byte_length_is_unchanged(self):
        path = self.book(1)

        def runner(arguments):
            completed = self.runner(arguments)
            contents = path.read_bytes()
            path.write_bytes(contents.replace(b"private_body", b"altered_body"))
            self.assertEqual(len(path.read_bytes()), len(contents))
            return completed

        summary = self.run_tool(1, runner=runner)
        self.assertEqual(summary["failed"], 1)
        self.assertEqual(summary["input_sha256_unchanged"], 0)
        result = self.results()[0]
        self.assertEqual(result["error"], {"code": "input_changed"})
        self.assertNotEqual(result["sha256_before"], result["sha256_after"])
        self.assertNotIn("result", result)

    def test_input_removed_during_cli_is_reported_as_hash_after_failure(self):
        path = self.book(1)

        def runner(arguments):
            completed = self.runner(arguments)
            path.unlink()
            return completed

        summary = self.run_tool(1, runner=runner)
        self.assertEqual(summary["failed"], 1)
        self.assertEqual(self.results()[0]["error"], {"code": "input_read_failed", "operation": "hash_after", "kind": "not_found"})

    def test_input_hash_before_failure_skips_that_file_and_continues(self):
        first = self.book(1)
        self.book(2)
        snapshot = DIAGNOSTICS._snapshot
        calls = 0

        def sometimes_denied(path):
            nonlocal calls
            calls += 1
            if path == first and calls == 1:
                raise PermissionError("private_title private_body")
            return snapshot(path)

        with mock.patch.object(DIAGNOSTICS, "_snapshot", side_effect=sometimes_denied):
            summary = self.run_tool(2)
        self.assertEqual((summary["succeeded"], summary["failed"]), (1, 1))
        self.assertEqual(len(self.calls[0][6:]), 1)
        self.assertEqual(self.results()[0]["error"]["operation"], "hash_before")
        self.assert_anonymous()

    def test_launch_failures_and_timeouts_do_not_save_exception_messages(self):
        self.book(1)
        for error in (OSError("private_title private_body"), subprocess.TimeoutExpired(["private_title"], 1, output=b"private_body")):
            with self.subTest(error=type(error).__name__):
                runner = mock.Mock(side_effect=error)
                self.assertEqual(self.run_tool(1, runner=runner)["failed"], 1)
                self.assert_anonymous()

    def test_output_reuse_is_allowed_and_other_output_files_are_untouched(self):
        self.book(1)
        self.run_tool(1)
        first = copy.deepcopy(self.results())
        keep = self.output / "keep.txt"
        keep.write_text("unrelated output content", encoding="utf-8")
        self.run_tool(1)
        self.assertEqual(self.results(), first)
        self.assertEqual(keep.read_text(encoding="utf-8"), "unrelated output content")
        self.assertEqual(sorted(path.name for path in self.output.iterdir()), ["keep.txt", "results.json", "summary.json"])

    def test_output_cannot_be_dataset_or_any_descendant(self):
        source = self.book(1)
        before = source.read_bytes()
        for output in (self.dataset, self.dataset / "new" / "output", self.dataset / ".." / self.dataset.name):
            with self.subTest(output=output):
                with self.assertRaises(DIAGNOSTICS.DiagnosticFailure) as caught:
                    self.run_tool(1, output=output)
                self.assertEqual(caught.exception.code, "output_inside_dataset")
                self.assertEqual(source.read_bytes(), before)
        self.assertEqual(self.calls, [])
        self.assertFalse((self.dataset / "new").exists())

    def test_output_symlink_into_dataset_is_rejected(self):
        self.book(1)
        alias = self.root / "output_alias"
        try:
            alias.symlink_to(self.dataset, target_is_directory=True)
        except (OSError, NotImplementedError):
            self.skipTest("directory symlinks are unavailable")
        with self.assertRaises(DIAGNOSTICS.DiagnosticFailure) as caught:
            self.run_tool(1, output=alias)
        self.assertEqual(caught.exception.code, "output_inside_dataset")
        self.assertEqual(self.calls, [])

    def assert_discovery_rejected_before_read(self, code="dataset_external_link"):
        runner = mock.Mock()
        with mock.patch.object(DIAGNOSTICS, "_snapshot") as snapshot:
            with self.assertRaises(DIAGNOSTICS.DiagnosticFailure) as caught:
                self.run_tool(1, runner=runner)
        self.assertEqual(caught.exception.code, code)
        self.assertEqual(str(caught.exception), code)
        snapshot.assert_not_called()
        runner.assert_not_called()
        self.assertFalse(self.output.exists())

    def test_external_txt_target_is_rejected_with_mocked_resolution(self):
        path = self.book(1)
        original_resolve = Path.resolve

        def resolve(candidate, *arguments, **options):
            if candidate == path:
                return self.root / "private_external.txt"
            return original_resolve(candidate, *arguments, **options)

        with mock.patch.object(Path, "resolve", autospec=True, side_effect=resolve):
            self.assert_discovery_rejected_before_read()

    def test_external_directory_target_is_rejected_with_mocked_resolution(self):
        self.book(1, nested=True)
        directory = self.dataset / "private_category"
        original_resolve = Path.resolve

        def resolve(candidate, *arguments, **options):
            if candidate == directory:
                return self.root / "private_external_directory"
            return original_resolve(candidate, *arguments, **options)

        with mock.patch.object(Path, "resolve", autospec=True, side_effect=resolve):
            self.assert_discovery_rejected_before_read()

    def test_external_file_symlink_is_rejected_before_read(self):
        external = self.root / "private_external.txt"
        external.write_text("private_body", encoding="utf-8")
        try:
            (self.dataset / "private_link.txt").symlink_to(external)
        except (OSError, NotImplementedError):
            self.skipTest("file symlinks are unavailable")
        self.assert_discovery_rejected_before_read()

    def test_external_directory_symlink_is_rejected_before_read(self):
        external = self.root / "private_external_directory"
        external.mkdir()
        (external / "private_external.txt").write_text("private_body", encoding="utf-8")
        try:
            (self.dataset / "private_link").symlink_to(external, target_is_directory=True)
        except (OSError, NotImplementedError):
            self.skipTest("directory symlinks are unavailable")
        self.assert_discovery_rejected_before_read()

    def test_internal_file_symlink_is_allowed_and_internal_directory_link_is_skipped(self):
        path = self.book(1, nested=True)
        try:
            (self.dataset / "private_link.txt").symlink_to(path)
            (self.dataset / "private_directory_link").symlink_to(path.parent, target_is_directory=True)
        except (OSError, NotImplementedError):
            self.skipTest("symlinks are unavailable")
        summary = self.run_tool(2)
        self.assertEqual((summary["succeeded"], summary["failed"]), (2, 0))
        self.assertEqual(summary["input_sha256_unchanged"], 2)
        self.assert_anonymous()

    def test_external_link_failure_preserves_existing_reports(self):
        path = self.book(1)
        self.run_tool(1)
        before = {path.name: path.read_bytes() for path in self.output.iterdir()}
        original_resolve = Path.resolve

        def resolve(candidate, *arguments, **options):
            if candidate == path:
                return self.root / "private_external.txt"
            return original_resolve(candidate, *arguments, **options)

        runner = mock.Mock()
        with mock.patch.object(Path, "resolve", autospec=True, side_effect=resolve):
            with mock.patch.object(DIAGNOSTICS, "_snapshot") as snapshot:
                with self.assertRaises(DIAGNOSTICS.DiagnosticFailure) as caught:
                    self.run_tool(1, runner=runner)
        self.assertEqual(caught.exception.code, "dataset_external_link")
        snapshot.assert_not_called()
        runner.assert_not_called()
        self.assertEqual({path.name: path.read_bytes() for path in self.output.iterdir()}, before)

    def test_count_mismatch_and_invalid_paths_fail_before_launch_or_output_creation(self):
        self.book(1)
        cases = [
            (self.cli, self.dataset, self.output, 2, "unexpected_file_count"),
            (self.cli, self.dataset, self.output, -1, "invalid_expected_count"),
            (self.root / "missing.exe", self.dataset, self.output, 1, "cli_not_file"),
            (self.cli, self.root / "missing", self.output, 1, "dataset_not_directory"),
            (self.cli, self.dataset, self.cli, 1, "output_not_directory"),
        ]
        for cli, dataset, output, count, code in cases:
            with self.subTest(code=code):
                with self.assertRaises(DIAGNOSTICS.DiagnosticFailure) as caught:
                    DIAGNOSTICS.run_diagnostics(cli, dataset, output, count, runner=self.runner)
                self.assertEqual(caught.exception.code, code)
        self.assertEqual(self.calls, [])
        self.assertFalse(self.output.exists())

    def test_command_length_counts_quotes_utf16_and_terminating_nul(self):
        arguments = ["C:\\工具 路径\\CLI.exe", "inspect", "--", 'C:\\书稿\\含😀 "引号".txt']
        quoted = subprocess.list2cmdline(arguments)
        self.assertEqual(DIAGNOSTICS.command_units(arguments), len(quoted.encode("utf-16-le")) // 2 + 1)
        self.assertGreater(DIAGNOSTICS.command_units(arguments), len(quoted) + 1)

    def test_exact_command_boundary_batches_without_exceeding_limit(self):
        files = [self.book(index) for index in range(1, 5)]
        prefix = [str(self.cli.resolve()), "inspect", "--json", "--preview", "0", "--"]
        limit = DIAGNOSTICS.command_units([*prefix, *map(str, files[:2])])
        batches = DIAGNOSTICS.make_batches(self.cli.resolve(), files, limit)
        self.assertEqual(batches, [files[:2], files[2:]])
        self.assertEqual([path for batch in batches for path in batch], files)
        for batch in batches:
            self.assertLessEqual(DIAGNOSTICS.command_units([*prefix, *map(str, batch)]), limit)
        summary = self.run_tool(4, command_limit=limit)
        self.assertEqual((summary["succeeded"], summary["batch_count"]), (4, 2))
        self.assertTrue(all(DIAGNOSTICS.command_units(arguments) <= limit for arguments in self.calls))

    def test_single_argument_that_cannot_fit_is_rejected_before_launch(self):
        path = self.book(1)
        prefix = [str(self.cli.resolve()), "inspect", "--json", "--preview", "0", "--"]
        limit = DIAGNOSTICS.command_units([*prefix, str(path)]) - 1
        with self.assertRaises(DIAGNOSTICS.DiagnosticFailure) as caught:
            self.run_tool(1, command_limit=limit)
        self.assertEqual(caught.exception.code, "command_argument_too_long")
        self.assertEqual(self.calls, [])
        self.assertFalse(self.output.exists())

    def test_invalid_first_batch_does_not_skip_later_batches(self):
        files = [self.book(index) for index in range(1, 4)]
        prefix = [str(self.cli.resolve()), "inspect", "--json", "--preview", "0", "--"]
        limit = DIAGNOSTICS.command_units([*prefix, str(files[0])])

        def runner(arguments):
            completed = self.runner(arguments)
            if len(self.calls) == 1:
                return subprocess.CompletedProcess(arguments, 0, b"private_body", b"")
            return completed

        summary = self.run_tool(3, runner=runner, command_limit=limit)
        self.assertEqual((summary["succeeded"], summary["failed"], summary["batch_count"]), (2, 1, 3))
        self.assertEqual(len(self.calls), 3)
        self.assert_anonymous()

    def test_main_defaults_exit_codes_and_console_output_are_anonymous(self):
        arguments = ["--cli", str(self.cli), "--dataset", str(self.dataset)]
        summary = {"samples": 1, "failed": 0, "input_sha256_unchanged": 1}
        for failures, unchanged, code in ((0, 1, 0), (1, 1, 1), (0, 0, 1)):
            summary = {**summary, "failed": failures, "input_sha256_unchanged": unchanged}
            stdout = io.StringIO()
            with mock.patch.object(DIAGNOSTICS, "run_diagnostics", return_value=summary) as run:
                with contextlib.redirect_stdout(stdout):
                    self.assertEqual(DIAGNOSTICS.main(arguments), code)
                self.assertEqual(run.call_args.args[2:], (DIAGNOSTICS.DEFAULT_OUTPUT, 100))
            self.assertEqual(json.loads(stdout.getvalue()), summary)
        stderr = io.StringIO()
        with mock.patch.object(DIAGNOSTICS, "run_diagnostics", side_effect=DIAGNOSTICS.DiagnosticFailure("unexpected_file_count")):
            with contextlib.redirect_stderr(stderr):
                self.assertEqual(DIAGNOSTICS.main(arguments), 2)
        self.assertIn("unexpected_file_count", stderr.getvalue())
        self.assertNotIn(str(self.dataset), stderr.getvalue())


if __name__ == "__main__":
    unittest.main()
