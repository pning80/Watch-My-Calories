#!/bin/bash
# Writes a concise Markdown test summary from an Xcode 16+ .xcresult bundle
# to $GITHUB_STEP_SUMMARY (or stdout locally). Never fails the build.
#
# Usage:
#   scripts/summarize-xcresult.sh "<title>" "<path-to.xcresult>"
set -uo pipefail

TITLE="${1:-iOS Test Results}"
BUNDLE="${2:-}"

if [ -z "$BUNDLE" ] || [ ! -d "$BUNDLE" ]; then
    echo "No .xcresult bundle found at: $BUNDLE" >&2
    exit 0
fi

SUMMARY_JSON="$(xcrun xcresulttool get test-results summary --path "$BUNDLE" 2>/dev/null || true)"
if [ -z "$SUMMARY_JSON" ]; then
    echo "xcresulttool summary unavailable for $BUNDLE" >&2
    exit 0
fi

OUT_FILE="${GITHUB_STEP_SUMMARY:-/dev/stdout}"

python3 - "$TITLE" "$OUT_FILE" <<'PY' <<<"$SUMMARY_JSON"
import json
import sys

title = sys.argv[1]
out_file = sys.argv[2]

try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(0)

result = data.get("result", "Unknown")
total = data.get("totalTestCount", 0)
passed = data.get("passedTests", 0)
failed = data.get("failedTests", 0)
skipped = data.get("skippedTests", 0)
failures = data.get("testFailures", [])

icon = "✅" if result == "Passed" else "❌"
lines = [
    f"### {icon} {title}",
    "",
    "| Result | Total | Passed | Failed | Skipped |",
    "| --- | ---: | ---: | ---: | ---: |",
    f"| **{result}** | {total} | {passed} | {failed} | {skipped} |",
    "",
]

if failures:
    lines.append("#### Failed Tests")
    for f in failures[:30]:
        name = f.get("testName", "Unknown")
        target = f.get("targetName", "")
        msg = (f.get("failureText", "") or "").replace("\n", " ").strip()
        if len(msg) > 220:
            msg = msg[:217] + "..."
        lines.append(f"- `{target}/{name}`: {msg}")
    if len(failures) > 30:
        lines.append(f"- *(and {len(failures) - 30} more — see uploaded `.xcresult` artifact)*")
    lines.append("")

with open(out_file, "a", encoding="utf-8") as out:
    out.write("\n".join(lines) + "\n")
PY
