#!/usr/bin/env python3
"""Unit tests for asc_prepare_resubmit.py helpers."""

import os
import pathlib
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import asc_prepare_resubmit as prepare
import asc_submit_review as asc


class ListingValidationTests(unittest.TestCase):
    def test_expected_keywords_are_exactly_the_limit(self):
        self.assertEqual(len(prepare.EXPECTED_KEYWORDS), prepare.KEYWORDS_LIMIT)
        self.assertEqual(
            prepare.validate_listing_text(
                "keywords", prepare.EXPECTED_KEYWORDS, prepare.KEYWORDS_LIMIT
            ),
            prepare.EXPECTED_KEYWORDS,
        )

    def test_expected_promo_fits(self):
        self.assertLessEqual(len(prepare.EXPECTED_PROMOTIONAL_TEXT), prepare.PROMOTIONAL_TEXT_LIMIT)
        self.assertIn("pick'em", prepare.EXPECTED_PROMOTIONAL_TEXT)
        self.assertIn("\u2014", prepare.EXPECTED_PROMOTIONAL_TEXT)

    def test_fastlane_metadata_files_match_expected(self):
        root = pathlib.Path(__file__).resolve().parents[1]
        keywords = (root / prepare.DEFAULT_KEYWORDS_PATH).read_text(encoding="utf-8").strip()
        promo = (root / prepare.DEFAULT_PROMOTIONAL_TEXT_PATH).read_text(encoding="utf-8").strip()
        self.assertEqual(keywords, prepare.EXPECTED_KEYWORDS)
        self.assertEqual(promo, prepare.EXPECTED_PROMOTIONAL_TEXT)

    def test_version_accepts_two_and_three_part(self):
        self.assertEqual(prepare.validate_version("4.0"), "4.0")
        self.assertEqual(prepare.validate_version(" 3.6.1 "), "3.6.1")

    def test_version_rejects_bad_shapes(self):
        with self.assertRaises(asc.AscFailure):
            prepare.validate_version("4")
        with self.assertRaises(asc.AscFailure):
            prepare.validate_version("4.0.0.1")
        with self.assertRaises(asc.AscFailure):
            prepare.validate_version("")

    def test_listing_text_rejects_empty_and_too_long(self):
        with self.assertRaises(asc.AscFailure):
            prepare.validate_listing_text("keywords", "   ", 100)
        with self.assertRaises(asc.AscFailure) as caught:
            prepare.validate_listing_text("keywords", "x" * 101, 100)
        self.assertIn("101 characters", str(caught.exception))

    def test_resolve_prefers_env_then_file_then_fallback(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = pathlib.Path(tmp) / "keywords.txt"
            path.write_text("from-file\n", encoding="utf-8")
            previous = os.environ.get("ASC_KEYWORDS")
            try:
                os.environ["ASC_KEYWORDS"] = "from-env"
                self.assertEqual(
                    prepare.resolve_listing_text("keywords", "ASC_KEYWORDS", str(path), "fallback", 100),
                    "from-env",
                )
                del os.environ["ASC_KEYWORDS"]
                self.assertEqual(
                    prepare.resolve_listing_text("keywords", "ASC_KEYWORDS", str(path), "fallback", 100),
                    "from-file",
                )
                self.assertEqual(
                    prepare.resolve_listing_text(
                        "keywords", "ASC_KEYWORDS", str(path / "missing"), "fallback", 100
                    ),
                    "fallback",
                )
            finally:
                if previous is None:
                    os.environ.pop("ASC_KEYWORDS", None)
                else:
                    os.environ["ASC_KEYWORDS"] = previous

    def test_listing_patch_uses_asc_field_names(self):
        patch = prepare.listing_patch("kw", "promo")
        self.assertEqual(patch, {"keywords": "kw", "promotionalText": "promo"})

    def test_find_locale(self):
        locs = [
            {"id": "fr", "attributes": {"locale": "fr-FR"}},
            {"id": "en", "attributes": {"locale": "en-US", "keywords": "old"}},
        ]
        self.assertEqual(prepare.find_locale(locs)["id"], "en")
        self.assertIsNone(prepare.find_locale(locs, "de-DE"))


class FakeClient:
    def __init__(self, states):
        self.states = list(states)
        self.gets = 0

    def request(self, method, path, json_body=None):
        self.gets += 1
        state = self.states.pop(0)
        return 200, {"data": {"id": "ver", "attributes": {"appStoreState": state}}}


class WaitAndPatchTests(unittest.TestCase):
    def test_wait_returns_when_developer_rejected(self):
        client = FakeClient(["WAITING_FOR_REVIEW", "WAITING_FOR_REVIEW", "DEVELOPER_REJECTED"])
        slept = []
        state = prepare.wait_until_editable(
            client,
            "ver",
            sleep=slept.append,
            interval=10,
            timeout=60,
            monotonic=lambda: 0 if len(slept) < 5 else 0,
        )
        self.assertEqual(state, "DEVELOPER_REJECTED")
        self.assertEqual(slept, [10, 10])
        self.assertEqual(client.gets, 3)

    def test_wait_times_out(self):
        client = FakeClient(["WAITING_FOR_REVIEW"] * 10)
        clock = {"t": 0}

        def monotonic():
            return clock["t"]

        def sleep(seconds):
            clock["t"] += seconds

        with self.assertRaises(asc.AscFailure) as caught:
            prepare.wait_until_editable(
                client,
                "ver",
                sleep=sleep,
                interval=10,
                timeout=20,
                monotonic=monotonic,
            )
        self.assertIn("Timed out", str(caught.exception))
        self.assertIn("WAITING_FOR_REVIEW", str(caught.exception))

    def test_patch_localization_rejects_mismatch(self):
        class Client:
            def request(self, method, path, json_body=None):
                return 200, {
                    "data": {
                        "id": "loc",
                        "attributes": {"keywords": "other", "promotionalText": "nope"},
                    }
                }

        loc = {"id": "loc", "attributes": {"locale": "en-US", "keywords": "old"}}
        with self.assertRaises(asc.AscFailure) as caught:
            prepare.patch_localization(Client(), loc, "kw", "promo")
        self.assertIn("keywords did not persist", str(caught.exception))

    def test_patch_localization_accepts_omitted_unchanged_echo(self):
        class Client:
            def request(self, method, path, json_body=None):
                # ASC sometimes omits unchanged attributes from the PATCH response.
                return 200, {"data": {"id": "loc", "attributes": {}}}

        loc = {"id": "loc", "attributes": {"locale": "en-US"}}
        present = prepare.patch_localization(Client(), loc, "kw", "promo")
        self.assertEqual(present["keywords"], "kw")
        self.assertEqual(present["promotionalText"], "promo")


if __name__ == "__main__":
    unittest.main()
