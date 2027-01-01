#!/bin/bash
# Selects, configures, and boots an available iOS 18+ iPhone Simulator for CI
# (or local headless runs), disabling hardware keyboard so software-keyboard
# XCUITests work reliably and optionally seeding a sample photo for
# PhotoLibraryFlowTests.
#
# Usage:
#   SIM_UDID="$(scripts/setup-ios-simulator.sh [--seed-photo])"
set -euo pipefail

SEED_PHOTO=false
if [ "${1:-}" = "--seed-photo" ]; then
    SEED_PHOTO=true
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

# Ensure the software keyboard appears on TextField taps in XCUITest
defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false

SIM_UDID="$(python3 - <<'PY'
import json
import re
import subprocess
import sys

def run_json(*args):
    out = subprocess.check_output(args, text=True)
    return json.loads(out)

runtimes = run_json("xcrun", "simctl", "list", "runtimes", "available", "-j").get("runtimes", [])
ios_runtimes = []
for rt in runtimes:
    if not rt.get("isAvailable", False):
        continue
    ident = rt.get("identifier", "")
    name = rt.get("name", "")
    if "iOS" not in ident and not name.startswith("iOS"):
        continue
    ver_str = rt.get("version", "0")
    ver_tuple = tuple(int(x) for x in re.findall(r'\d+', ver_str))
    if ver_tuple and ver_tuple[0] >= 18:
        ios_runtimes.append((ver_tuple, ident, name))

if not ios_runtimes:
    sys.exit("ERROR: No available iOS 18+ simulator runtime found.")

# Prefer highest available iOS runtime
ios_runtimes.sort(key=lambda x: x[0], reverse=True)
devices_by_runtime = run_json("xcrun", "simctl", "list", "devices", "available", "-j").get("devices", {})

preferred_names = [
    "iPhone 16 Pro",
    "iPhone 16",
    "iPhone 17 Pro",
    "iPhone 17",
    "iPhone 15 Pro",
    "iPhone 15",
]

for ver_tuple, ident, rt_name in ios_runtimes:
    devices = [
        d for d in devices_by_runtime.get(ident, [])
        if d.get("isAvailable", False) and "iPhone" in d.get("name", "")
    ]
    if not devices:
        continue
    for pref in preferred_names:
        for d in devices:
            if d["name"] == pref:
                print(f"Selected simulator: {d['name']} ({rt_name}) [{d['udid']}]", file=sys.stderr)
                print(d["udid"])
                sys.exit(0)
    # Fallback: first available iPhone on this runtime
    chosen = devices[0]
    print(f"Selected fallback simulator: {chosen['name']} ({rt_name}) [{chosen['udid']}]", file=sys.stderr)
    print(chosen["udid"])
    sys.exit(0)

sys.exit("ERROR: No available iPhone simulator found for iOS 18+ runtimes.")
PY
)"

xcrun simctl boot "$SIM_UDID" >&2 2>/dev/null || true
xcrun simctl bootstatus "$SIM_UDID" -b >&2

if [ "$SEED_PHOTO" = true ]; then
    SAMPLE_PHOTO="$ROOT/WatchMyCalories/WatchMyCalories/DevelopmentAssets.xcassets/FoodPhoto1.imageset/FoodPhoto1.jpeg"
    if [ -f "$SAMPLE_PHOTO" ]; then
        xcrun simctl addmedia "$SIM_UDID" "$SAMPLE_PHOTO" >&2
        echo "Seeded simulator photo library with FoodPhoto1.jpeg" >&2
    fi
fi

echo "$SIM_UDID"
