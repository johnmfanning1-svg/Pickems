#!/usr/bin/env python3
"""Cancel an open App Review submission and update listing keywords/promo.

Finds the iOS appStoreVersion, cancels its review submission when one is still
cancelable, waits until the version is DEVELOPER_REJECTED or
PREPARE_FOR_SUBMISSION, and PATCHes the en-US localization's keywords and
promotionalText. Does not attach a build or create a new review submission.

Env:
  ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8   same secrets as submit-review.yml
  ASC_VERSION                             marketing version, for example 4.0
  ASC_KEYWORDS                            optional; otherwise the Fastlane file
  ASC_PROMOTIONAL_TEXT                    optional; otherwise the Fastlane file
  ASC_DRY_RUN                             true (default) or false

The key, the JWT, and the issuer id are never printed.
"""

from __future__ import annotations

import os
import re
import sys
import time
from pathlib import Path
from typing import Callable

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import asc_cancel_review as cancel  # noqa: E402
import asc_submit_review as asc  # noqa: E402

KEYWORDS_LIMIT = 100
PROMOTIONAL_TEXT_LIMIT = 170
LOCALE = "en-US"
DEFAULT_KEYWORDS_PATH = "fastlane/metadata/en-US/keywords.txt"
DEFAULT_PROMOTIONAL_TEXT_PATH = "fastlane/metadata/en-US/promotional_text.txt"
EXPECTED_KEYWORDS = (
    "bowl,bowls,bowl game picks,bowl challenge,bowl confidence,"
    "bracket,CFP,playoff,postseason,office pool"
)
EXPECTED_PROMOTIONAL_TEXT = (
    "Bowl season is here. Run a private bowl pick'em — every bowl game and the "
    "College Football Playoff. Always ad-free, no gambling, one purchase."
)
EXPECTED_EDITABLE_STATES = frozenset({
    "DEVELOPER_REJECTED",
    "PREPARE_FOR_SUBMISSION",
})
POLL_INTERVAL_SECONDS = 10
POLL_TIMEOUT_SECONDS = 10 * 60


def validate_version(version: str) -> str:
    version = (version or "").strip()
    if not re.fullmatch(r"\d+\.\d+(?:\.\d+)?", version):
        raise asc.AscFailure(f"version must look like 4.0 or 3.6.1 (got {version!r}).")
    return version


def validate_listing_text(name: str, value: str, limit: int) -> str:
    text = (value or "").strip()
    if not text:
        raise asc.AscFailure(f"{name} is empty.")
    if len(text) > limit:
        raise asc.AscFailure(
            f"{name} is {len(text)} characters; App Store Connect allows {limit}."
        )
    return text


def read_metadata_file(path: str) -> str:
    file_path = Path(path)
    if not file_path.is_file():
        raise asc.AscFailure(f"Metadata file {path} is missing.")
    return file_path.read_text(encoding="utf-8")


def resolve_listing_text(name: str, env_name: str, path: str, fallback: str, limit: int) -> str:
    raw = os.environ.get(env_name, "")
    if raw.strip():
        return validate_listing_text(name, raw, limit)
    if Path(path).is_file():
        return validate_listing_text(name, read_metadata_file(path), limit)
    return validate_listing_text(name, fallback, limit)


def find_locale(localizations: list[dict], locale: str = LOCALE) -> dict | None:
    for loc in localizations:
        if asc._attrs(loc).get("locale") == locale:
            return loc
    return None


def listing_patch(keywords: str, promotional_text: str) -> dict:
    return {"keywords": keywords, "promotionalText": promotional_text}


def find_ios_version(versions: list[dict], version_string: str) -> dict | None:
    return next(
        (
            version
            for version in versions
            if asc._is_ios(version) and asc._attrs(version).get("versionString") == version_string
        ),
        None,
    )


def wait_until_editable(
    client: asc.AscClient,
    version_id: str,
    *,
    sleep: Callable[[float], None] = time.sleep,
    interval: int = POLL_INTERVAL_SECONDS,
    timeout: int = POLL_TIMEOUT_SECONDS,
    monotonic: Callable[[], float] = time.monotonic,
) -> str:
    """Poll appStoreState until it is editable after a cancel, or raise."""
    deadline = monotonic() + timeout
    state = ""
    while True:
        _, body = client.request("GET", f"/v1/appStoreVersions/{version_id}")
        state = asc._attrs((body or {}).get("data")).get("appStoreState") or ""
        asc.log(f"appStoreVersion {version_id} appStoreState={state}")
        if state in EXPECTED_EDITABLE_STATES:
            return state
        if monotonic() >= deadline:
            raise asc.AscFailure(
                f"Timed out after {timeout // 60} minutes waiting for "
                f"appStoreVersion {version_id} to become "
                f"{' or '.join(sorted(EXPECTED_EDITABLE_STATES))} "
                f"(last state: {state or 'unknown'})."
            )
        sleep(interval)


def cancel_open_submission(client: asc.AscClient, submission: dict) -> str:
    sub_id = submission["id"]
    asc.log(f"PATCH /v1/reviewSubmissions/{sub_id} canceled=true")
    _, body = client.request(
        "PATCH",
        f"/v1/reviewSubmissions/{sub_id}",
        json_body={
            "data": {
                "type": "reviewSubmissions",
                "id": sub_id,
                "attributes": {"canceled": True},
            }
        },
    )
    return asc._attrs((body or {}).get("data")).get("state") or ""


def patch_localization(
    client: asc.AscClient,
    localization: dict,
    keywords: str,
    promotional_text: str,
) -> dict:
    loc_id = localization["id"]
    patch = listing_patch(keywords, promotional_text)
    _, body = client.request(
        "PATCH",
        f"/v1/appStoreVersionLocalizations/{loc_id}",
        json_body={
            "data": {
                "type": "appStoreVersionLocalizations",
                "id": loc_id,
                "attributes": patch,
            }
        },
    )
    updated = asc._attrs((body or {}).get("data"))
    present = dict(asc._attrs(localization))
    present.update(patch)
    present.update({key: value for key, value in updated.items() if value})
    if present.get("keywords") != keywords:
        raise asc.AscFailure(
            f"Locale {LOCALE} keywords did not persist (got {present.get('keywords')!r})."
        )
    if present.get("promotionalText") != promotional_text:
        raise asc.AscFailure(
            "Locale "
            f"{LOCALE} promotionalText did not persist (got {present.get('promotionalText')!r})."
        )
    return present


def format_summary(info: dict) -> str:
    lines = [
        "Prepare App Review resubmit",
        f"App: {asc.BUNDLE_ID} ({asc.APP_ID}) {asc.PLATFORM}",
        f"Version: {info.get('version_string')} ({info.get('version_id')})",
        f"Version state before: {info.get('state_before')}",
        f"Review submission: {info.get('submission_id') or '(none)'} "
        f"({info.get('submission_state_before') or 'n/a'})",
        f"Cancel: {info.get('cancel_note')}",
        f"Version state after cancel/wait: {info.get('state_after') or '(not changed)'}",
        f"Locale {LOCALE} localization: {info.get('localization_id')}",
        f"keywords ({len(info.get('keywords') or '')}): {info.get('keywords')}",
        f"promotionalText ({len(info.get('promotional_text') or '')}): {info.get('promotional_text')}",
        f"Metadata: {info.get('metadata_note')}",
        f"dry_run: {info.get('dry_run')}",
    ]
    return "\n".join(lines)


def run(client: asc.AscClient, version_string: str, keywords: str, promotional_text: str, dry_run: bool) -> int:
    versions = asc.list_versions(client)
    target = find_ios_version(versions, version_string)
    if not target:
        raise asc.AscFailure(f"No iOS appStoreVersion {version_string} found.")
    state_before = asc._attrs(target).get("appStoreState")
    asc.log(f"Version {version_string} ({target['id']}) state: {state_before}")

    submission = cancel.find_submission(client, target["id"])
    submission_id = submission.get("id") if submission else None
    submission_state = asc._attrs(submission).get("state") if submission else None
    if submission:
        asc.log(f"Review submission {submission_id} state: {submission_state}")
    else:
        asc.log(f"No cancelable review submission contains version {version_string}.")

    already_editable = state_before in EXPECTED_EDITABLE_STATES
    if not submission and not already_editable:
        raise asc.AscFailure(
            f"No cancelable review submission contains version {version_string}, "
            f"and appStoreState is {state_before or 'unknown'} "
            f"(need {' or '.join(sorted(EXPECTED_EDITABLE_STATES))})."
        )

    if dry_run:
        if submission:
            cancel_note = (
                f"would cancel reviewSubmission {submission_id} ({submission_state}) "
                f"and wait for {' or '.join(sorted(EXPECTED_EDITABLE_STATES))}"
            )
        else:
            cancel_note = f"already {state_before}; would skip cancel"
        state_after = state_before
    else:
        if submission:
            cancel_open_submission(client, submission)
            state_after = wait_until_editable(client, target["id"])
            cancel_note = (
                f"canceled reviewSubmission {submission_id} ({submission_state}); "
                f"version is {state_after}"
            )
        else:
            state_after = state_before
            cancel_note = f"already {state_before}; skipped cancel"

    localizations = asc.list_localizations(client, target["id"])
    loc = find_locale(localizations)
    if not loc or not loc.get("id"):
        raise asc.AscFailure(
            f"appStoreVersion {version_string} has no {LOCALE} localization to patch."
        )
    current = asc._attrs(loc)
    asc.log(
        f"{LOCALE} localization {loc['id']}: "
        f"current keywords={current.get('keywords')!r} "
        f"promotionalText={current.get('promotionalText')!r}"
    )

    if dry_run:
        metadata_note = (
            f"would PATCH {LOCALE} localization {loc['id']} keywords and promotionalText"
        )
    else:
        patch_localization(client, loc, keywords, promotional_text)
        metadata_note = f"updated {LOCALE} localization {loc['id']}"

    summary = {
        "version_string": version_string,
        "version_id": target["id"],
        "state_before": state_before,
        "state_after": state_after,
        "submission_id": submission_id,
        "submission_state_before": submission_state,
        "cancel_note": cancel_note,
        "localization_id": loc["id"],
        "keywords": keywords,
        "promotional_text": promotional_text,
        "metadata_note": metadata_note,
        "dry_run": dry_run,
    }
    text = format_summary(summary)
    asc.log(text)
    asc.write_step_summary(text)
    return 0


def main() -> int:
    try:
        version = validate_version(os.environ.get("ASC_VERSION", ""))
        keywords = resolve_listing_text(
            "keywords",
            "ASC_KEYWORDS",
            DEFAULT_KEYWORDS_PATH,
            EXPECTED_KEYWORDS,
            KEYWORDS_LIMIT,
        )
        promotional_text = resolve_listing_text(
            "promotional text",
            "ASC_PROMOTIONAL_TEXT",
            DEFAULT_PROMOTIONAL_TEXT_PATH,
            EXPECTED_PROMOTIONAL_TEXT,
            PROMOTIONAL_TEXT_LIMIT,
        )
        dry_run = asc.parse_bool(os.environ.get("ASC_DRY_RUN"), default=True)
        key_id = asc.require_env("ASC_KEY_ID").strip()
        issuer_id = asc.require_env("ASC_ISSUER_ID").strip()
        raw_key = asc.require_env("ASC_KEY_P8")
        for secret in (key_id, issuer_id, raw_key):
            asc.note_secret(secret)
        pem = asc.load_p8(raw_key)
        asc.note_secret(pem)
        asc.assert_ec_key(pem)
        client = asc.AscClient(key_id, issuer_id, pem)
        return run(client, version, keywords, promotional_text, dry_run)
    except asc.AscFailure as exc:
        asc.log(f"ERROR: {exc}")
        return 1
    except Exception as exc:
        asc.log(f"ERROR: {type(exc).__name__}: {exc}")
        return 1


if __name__ == "__main__":
    sys.exit(main())
