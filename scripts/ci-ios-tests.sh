#!/usr/bin/env bash
# Runs the PickemsTests unit tests on an iPhone simulator. Used by the iOS
# tests PR workflow and as a gate in testflight.yml before archive/upload.
set -euo pipefail
PROJECT="${PROJECT:-Pickems.xcodeproj}"
SCHEME="${SCHEME:-Pickems}"
OUT="${RUNNER_TEMP:-/tmp}"
mkdir -p "$OUT/logs"
udid=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
d=json.load(sys.stdin)["devices"]
best=None
for rt,devs in d.items():
    if "iOS" not in rt: continue
    v=tuple(int(x) for x in rt.rsplit("iOS-",1)[-1].split("-") if x.isdigit())
    for dev in devs:
        if dev["name"].startswith("iPhone") and (best is None or v>best[0]):
            best=(v,dev["udid"],dev["name"],rt)
if not best: sys.exit("no iPhone simulator")
print(best[1]); print(best[2],best[3],file=sys.stderr)')
echo "Using simulator $udid"
rm -rf "$OUT/TestResults.xcresult"
set +e
xcodebuild test \
  -project "$PROJECT" -scheme "$SCHEME" \
  -destination "id=$udid" \
  -only-testing:PickemsTests \
  -derivedDataPath "$OUT/TestDerivedData" \
  -resultBundlePath "$OUT/TestResults.xcresult" \
  -skipPackagePluginValidation -skipMacroValidation \
  CODE_SIGNING_ALLOWED=NO \
  > "$OUT/logs/test.log" 2>&1
rc=$?
set -e
# Counts come from the .xcresult bundle (Swift Testing and XCTest alike),
# not from grepping test.log.
# Floor on passed + expected failures. 714 before Follow current league.
# Follow current league adds 11 tests. Season Ledger adds 15, review fixes add 5.
# Ledger refresh banner adds 4. Reopen Selections confirm adds 4.
# ReopenSelectionsWriter success-path tests replace write-order constant (+1 net). Do not lower this.
# Season Ledger polish adds 4 (collapsed weeks + column width).
# Mode B bowl season adds 4 tests in CFBBowlSeasonTests.
# Commissioner Settings hub (hybrid save, toolbar, Skip Selections eligibility, pickems summary) adds 6 tests.
# Commissioner Settings search index adds 9 tests; availability + match tightening adds 3 more.
# Commissioner Settings follow-ups (skip week id + in-flight guard) add 2 tests.
# League Pickems chart header row alignment adds 4 tests.
# Bowl season only PR1 (SeasonScope, active week, Mode B resolution) adds 8 tests.
# Bowl season only PR2 (create wizard season format, D4 window, rules assembly) adds 8 tests.
# Bowl season only PR2 LGTM (bowl-only week short-circuit, D4 season window, cross-season future week) adds 4 tests.
# Bowl season only PR3 (league experience UX, Mode B week id alignment, January resolve, experience tests) adds 8 tests.
# Bowl season only PR4 (commissioner season format hub/search/save) adds 8 tests.
# Bowl-only late-join banner gating and dismiss coverage adds 4 tests on PR4 stack.
# Season-scope switch guard, save path, and locked late-join coverage adds 5 tests.
# Bowl pool PR B: CFP/pool helper + settings encode tests (+10).
# Bowl pool PR C: client seed, TBD pick guard (+5); rules-safe spread patches (+3).
# Bowl pool PR D: commissioner pool UI support + search (+10); review follow-ups (+4).
# CFP playoff card chrome (PlayoffPickAccentTests) adds 11 tests.
# Playoff seal layout scaling (PlayoffSealLayoutTests) adds 3 tests.
# Bowl season explainer pop-up adds 27 tests (1019→1046).
# In-app Alert Center (AlertCenterTests + AppSheet alertCenter id) adds 17 tests.
# Alert Center review follow-ups (client sort + per-section unavailable) add 3 tests.
# Bowl pick list chrome (kickoff day headers + live tallies) adds 8 tests.
# iOS 4.0.1 league header polish (toolbar badge + mark-all-read state) adds 5 tests.
# Alert Center Bowl Season explainer pinned row adds 4 tests.
# App Message detail deep-link CTA + date formatting adds 3 tests.
# Team theme prominent buttons + chromatic accent contrast adds 3 tests.
# Bowl Season slate UX + LGTM fixes (TBD pool, stacked preview) adds 5 tests.
# TBD bowl rows + placeholder rank guards (#243) adds 4 tests.
# Collapsible kickoff-day section headers adds 7 tests.
# Playoff final CFP card dense layout snapshot tests (#253 follow-up) add 2 tests.
# CFP team-color split redesign: removed 16 sheen tests, added 12 contrast/deco tests.
# League teardown callable (+2 GroupDissolvePolicy tests).
# Pickems playoff scope pills + density accessory row adds 6 tests (5 Swift Testing + 1 snapshot).
# Voided slate game status (#234): decode/presentation (+1), contrast/board (+4), LGTM follow-up (+5).
# Playoff scope follow-up: +2 picker policy tests, +2 narrow-row layout tests, +1 snapshot test.
# Marketing web snapshot exports add 4 XCTest cases.
# Home scoreboard CFP row snapshots (+2 XCTest) and playoff contrast/info tests (+6 Swift Testing).
# Home Playoff / Bowls filter chips (+5 Swift Testing, +2 XCTest snapshots).
MIN_EXPECTED_TESTS="${MIN_EXPECTED_TESTS:-1201}"
grep -iE "error:|Test case .* failed|\*\* TEST" "$OUT/logs/test.log" | tail -n 200 || true
summary="$OUT/logs/test-summary.json"
if ! xcrun xcresulttool get test-results summary --path "$OUT/TestResults.xcresult" --format json > "$summary" 2>"$OUT/logs/xcresulttool.err"; then
  echo "::error::Could not read test summary from TestResults.xcresult:"
  cat "$OUT/logs/xcresulttool.err" || true
  [ $rc -ne 0 ] || rc=1
else
  read -r total passed failed skipped expected_failures < <(python3 - "$summary" <<'PY' || true
import json, sys
try:
    d = json.load(open(sys.argv[1]))
    print(int(d["totalTestCount"]), int(d.get("passedTests", 0)), int(d.get("failedTests", 0)),
          int(d.get("skippedTests", 0)), int(d.get("expectedFailures", 0)))
except Exception as e:
    print(f"could not parse test summary: {e}", file=sys.stderr)
PY
)
  if [ -z "${total:-}" ]; then
    echo "::error::Could not parse the xcresult test summary ($summary); no test counts available."
    [ $rc -ne 0 ] || rc=1
  fi
  total="${total:-0}"; passed="${passed:-0}"; failed="${failed:-0}"
  skipped="${skipped:-0}"; expected_failures="${expected_failures:-0}"
  counted=$(( passed + expected_failures ))
  line="${total} total, ${passed} passed, ${failed} failed, ${skipped} skipped, ${expected_failures} expected failures"
  echo "Test results: ${line}"
  if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    echo "- iOS unit tests: ${line} (minimum expected ${MIN_EXPECTED_TESTS})" >> "$GITHUB_STEP_SUMMARY"
  fi
  if [ "${failed}" != "0" ]; then
    echo "Failed tests:"
    python3 - "$summary" <<'PY' || true
import json, sys
for f in json.load(open(sys.argv[1])).get("testFailures", []):
    print(f"  {f.get('testIdentifierString') or f.get('testName')}: {f.get('failureText', '')}")
PY
  fi
  if [ "${counted}" -lt "${MIN_EXPECTED_TESTS}" ]; then
    echo "::error::Only ${counted} tests passed (${passed}) or were expected failures (${expected_failures}); need at least ${MIN_EXPECTED_TESTS}. Tests may have been skipped, failed, or dropped from the target."
    [ $rc -ne 0 ] || rc=1
  fi
fi
if [ $rc -ne 0 ]; then
  echo "::error::xcodebuild test failed (exit $rc). Last 150 log lines:"
  tail -n 150 "$OUT/logs/test.log"
fi
exit $rc
