"""Synthetic tests only. No original books or archives are needed."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

if __package__:
    from . import run_local_holdout as holdout
    from . import test_compare_txt_structure as fixtures
else:
    import run_local_holdout as holdout
    import test_compare_txt_structure as fixtures


def digest(data):
    return hashlib.sha256(data).hexdigest()


class HoldoutTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.cli = self.root / "mock-private.exe"
        self.cli.write_bytes(b"fixture")
        self.controls = self.root / "controls.json"
        self.hashes = [digest(f"control-{i}".encode()) for i in range(100)]
        self.write_controls()
        self.file = self.root / "inputs" / "H001.txt"
        self.file.parent.mkdir()
        self.file.write_bytes(fixtures.RAW)
        self.sample = {"sample_id": "H001", "sha256": digest(fixtures.RAW), "input_bytes": len(fixtures.RAW)}
        self.manifest = self.root / "samples.json"
        self.write_samples()
        self.result = fixtures.rust_result()

    def write_controls(self):
        self.controls.write_text(json.dumps({
            "summary": {"stage": holdout.structure.STAGE, "schema_version": 1,
                        "samples": 100, "succeeded": 100, "failed": 0},
            "results": [{"sha256_before": sha, "sha256_after": sha, "input_unchanged": True,
                         "result": {"source_coverage_verified": True}} for sha in self.hashes],
        }), encoding="utf8")

    def write_samples(self, extra=None):
        samples = [self.sample] if extra is None else [self.sample, extra]
        self.manifest.write_text(json.dumps({"samples": samples, "schema_version": 1}), encoding="utf8")

    def runner(self, args):
        self.assertEqual(args, [str(self.cli), "structure", "--json", "--titles", "--", str(self.file)])
        return subprocess.CompletedProcess(args, 0, json.dumps({
            "stage": "book_structure", "schema_version": 1,
            "results": [{"path": str(self.file), "result": self.result}],
        }).encode(), b"")

    def replay(self, name="current", reference=None, runner=None):
        return holdout.run(self.cli, name, root=self.root, controls=self.controls,
                           reference=reference, runner=runner or self.runner)

    def report(self, name="current"):
        text = (self.root / name / "results.json").read_text(encoding="utf8")
        for private in (self.root.name, self.cli.name, fixtures.PRIVATE, "段落一", "章丙", "尾段"):
            self.assertNotIn(private, text)
        doc = json.loads(text)
        self.assertEqual(doc["summary"], json.loads((self.root / name / "summary.json").read_text(encoding="utf8")))
        return doc["results"][0]

    def test_complete_reconstruction_and_privacy(self):
        summary = self.replay()
        self.assertEqual(summary["decoded_reconstructions_verified"], 1)
        self.assertEqual(summary["source_coverage_verified"], 1)
        self.assertEqual(summary["input_sha256_unchanged"], 1)
        self.assertEqual((summary["volumes"], summary["chapters"], summary["nul_character_count"]), (2, 3, 1))
        self.assertEqual(self.report()["result"]["decoded_utf8_sha256"], digest(fixtures.RAW))

    def test_bom_matches_fingerprint_of_decoded_utf8(self):
        raw = ("\ufeff" + fixtures.RAW.decode()).encode("utf-16-le")
        self.result.update(encoding="utf16_le_bom", input_bytes=len(raw))
        self.assertEqual(holdout._verify(self.result, raw)["decoded_utf8_sha256"], digest(fixtures.RAW))

    def test_reference_tracks_titles_without_storing_them(self):
        self.replay("baseline")
        self.assertEqual(self.replay("same", "baseline")["structures_different"], 0)
        self.result["book"]["volumes"][0]["name"] += "修订"
        self.assertEqual(self.replay(reference="baseline")["structures_different"], 1)
        self.assertFalse(self.report()["matches_reference"])

    def test_byte_gap_or_overlap_fails(self):
        self.result["book"]["volumes"][0]["chapters"][0]["source"]["start_byte"] += 1
        self.assertEqual(self.replay()["failed"], 1)
        self.assertEqual(self.report()["error"], "source_byte_coverage")

    def test_uncovered_tail_fails(self):
        self.result["book"]["volumes"][-1]["chapters"].clear()
        self.assertEqual(self.replay()["source_coverage_verified"], 0)
        self.assertEqual(self.report()["error"], "incomplete_source_coverage")

    def test_rejected_control_overlap_before_launch(self):
        self.hashes[0] = self.sample["sha256"]
        self.write_controls()
        with self.assertRaisesRegex(holdout.Failure, "control_overlap"):
            self.replay(runner=lambda _: self.fail("unexpected launch"))

    def test_incomplete_or_duplicate_controls_rejected(self):
        self.hashes[1] = self.hashes[0]
        self.write_controls()
        with self.assertRaisesRegex(holdout.Failure, "duplicate_controls"):
            self.replay()
        self.hashes.pop()
        self.write_controls()
        with self.assertRaisesRegex(holdout.Failure, "incomplete_controls"):
            self.replay()

    def test_manifest_rejects_duplicate_inputs_and_private_ids(self):
        self.write_samples(dict(self.sample, sample_id="H002"))
        with self.assertRaisesRegex(holdout.Failure, "duplicate_holdout"):
            self.replay()
        self.sample["sample_id"] = "../private"
        self.write_samples()
        with self.assertRaisesRegex(holdout.Failure, "invalid_sample_id"):
            self.replay()

    def test_unverified_input_or_changed_manifest_rejected(self):
        self.file.write_bytes(b"x" * len(fixtures.RAW))
        with self.assertRaisesRegex(holdout.Failure, "manifest_mismatch"):
            self.replay()
        self.sample["input_bytes"] = holdout.MAX_BYTES + 1
        self.write_samples()
        with self.assertRaisesRegex(holdout.Failure, "invalid_size"):
            self.replay()

    def test_modified_book_drops_results(self):
        def change(args):
            self.file.write_bytes(b"changed")
            return self.runner(args)
        self.assertEqual(self.replay(runner=change)["input_sha256_unchanged"], 0)
        self.assertNotIn("result", self.report())
        self.assertEqual(self.report()["error"], "input_changed")

    def test_cli_crash_and_timeout_do_not_persist_private_errors(self):
        def crash(args):
            return subprocess.CompletedProcess(args, 139, b"", fixtures.PRIVATE.encode())

        def timeout(args):
            raise subprocess.TimeoutExpired(args, 60, output=fixtures.PRIVATE.encode())

        self.assertEqual(self.replay("crash", runner=crash)["failed"], 1)
        self.assertEqual(self.report("crash")["error"], "invalid_exit_code")
        self.assertEqual(self.replay(runner=timeout)["failed"], 1)
        self.assertEqual(self.report()["error"], "cli_timeout")

    def test_run_and_reference_names_cannot_escape_or_overwrite(self):
        for name in ("..", "../other", "inputs", "one/two", "C:\\x", ""):
            with self.subTest(name=name), self.assertRaisesRegex(holdout.Failure, "invalid_run_name"):
                self.replay(name)
        self.replay()
        before = self.report()
        with self.assertRaisesRegex(holdout.Failure, "run_already_exists"):
            self.replay()
        self.assertEqual(self.report(), before)
        with self.assertRaisesRegex(holdout.Failure, "invalid_run_name"):
            self.replay("later", "../baseline")

    def test_changed_cli_prevents_publication(self):
        def change(args):
            self.cli.write_bytes(b"replacement")
            return self.runner(args)
        with self.assertRaisesRegex(holdout.Failure, "cli_changed"):
            self.replay(runner=change)
        self.assertFalse((self.root / "current").exists())

    def test_unknown_cli_fields_fail_closed(self):
        self.result["book"]["volumes"][0]["chapters"][0]["body"] = fixtures.PRIVATE
        self.assertEqual(self.replay()["failed"], 1)
        self.assertEqual(self.report()["error"], "unexpected_fields")

    def test_resolved_link_outside_anonymous_inputs_is_rejected(self):
        original = Path.resolve
        def redirected(path, *args, **kwargs):
            if path == self.file:
                return self.cli
            return original(path, *args, **kwargs)

        with patch.object(Path, "resolve", redirected), self.assertRaisesRegex(holdout.Failure, "invalid_local_file"):
            self.replay()


if __name__ == "__main__":
    unittest.main()
