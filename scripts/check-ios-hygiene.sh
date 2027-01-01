#!/bin/bash
# Static hygiene and project integrity gate for the Watch My Calories iOS app.
# Runs on Linux (ubuntu-latest) or macOS in ~1 second without Xcode.
#
# Checks:
#   1. Every .swift file under WatchMyCalories/, WatchMyCaloriesTests/, and
#      WatchMyCaloriesUITests/ (plus WatchMyCalories/ImageStorage.swift) is
#      registered in project.pbxproj (PBXFileReference + PBXSourcesBuildPhase),
#      with no stale/missing Swift file references, duplicate PBX IDs, or
#      unbalanced braces/parens.
#   2. MARKETING_VERSION and CURRENT_PROJECT_VERSION match between project.yml
#      and project.pbxproj.
#   3. Info.plist, PrivacyInfo.xcprivacy, WatchMyCalories.entitlements, and
#      ExportOptions.plist are valid XML property lists.
#   4. Secret & AdMob hygiene: no real production AdMob IDs, non-empty
#      APP_BACKEND_API_KEY, or hardcoded Google/Gemini API keys are committed.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

python3 - "$ROOT" <<'PY'
import os
import plistlib
import re
import sys

root = sys.argv[1]
errors = []

ios_root = os.path.join(root, "WatchMyCalories")
pbx_path = os.path.join(ios_root, "WatchMyCalories.xcodeproj", "project.pbxproj")
yml_path = os.path.join(ios_root, "project.yml")

with open(pbx_path, "r", encoding="utf-8") as f:
    pbx = f.read()

# 1a. Balanced braces/parens and unique PBX object IDs
clean_pbx = re.sub(r'/\*.*?\*/', '', pbx, flags=re.S)
clean_pbx = re.sub(r'"(?:\\.|[^"\\])*"', '""', clean_pbx)
if clean_pbx.count("{") != clean_pbx.count("}"):
    errors.append("project.pbxproj: unbalanced curly braces")
if clean_pbx.count("(") != clean_pbx.count(")"):
    errors.append("project.pbxproj: unbalanced parentheses")

obj_defs = re.findall(r'^\t\t([0-9A-F]{24})\b.*? = \{', pbx, re.M)
if len(obj_defs) != len(set(obj_defs)):
    seen = set()
    dups = sorted({x for x in obj_defs if x in seen or seen.add(x)})
    errors.append(f"project.pbxproj: duplicate PBX object IDs: {', '.join(dups)}")

# 1b. Every Swift file on disk is registered in PBXFileReference and PBXSourcesBuildPhase
expected_swift = set()
for rel_dir in ["WatchMyCalories", "WatchMyCaloriesTests", "WatchMyCaloriesUITests"]:
    full_dir = os.path.join(ios_root, rel_dir)
    for fn in sorted(os.listdir(full_dir)):
        if fn.endswith(".swift"):
            expected_swift.add(fn)
if os.path.exists(os.path.join(ios_root, "ImageStorage.swift")):
    expected_swift.add("ImageStorage.swift")

ref_swift = set(re.findall(r'lastKnownFileType = sourcecode\.swift; path = ([^;]+\.swift);', pbx))
src_swift = set(re.findall(r'/\* ([^*\s]+\.swift) in Sources \*/', pbx))

missing_refs = sorted(expected_swift - ref_swift)
missing_srcs = sorted(expected_swift - src_swift)
stale_refs = sorted(ref_swift - expected_swift)

if missing_refs:
    errors.append(f"project.pbxproj missing PBXFileReference for: {', '.join(missing_refs)}")
if missing_srcs:
    errors.append(f"project.pbxproj missing PBXSourcesBuildPhase for: {', '.join(missing_srcs)}")
if stale_refs:
    errors.append(f"project.pbxproj references missing Swift files: {', '.join(stale_refs)}")

# 2. Version parity between project.yml and project.pbxproj
with open(yml_path, "r", encoding="utf-8") as f:
    yml = f.read()

yml_mkt = re.search(r'^\s*MARKETING_VERSION:\s*"?([^"\n]+)"?', yml, re.M)
yml_build = re.search(r'^\s*CURRENT_PROJECT_VERSION:\s*"?([^"\n]+)"?', yml, re.M)
pbx_mkts = set(re.findall(r'MARKETING_VERSION = ([^;]+);', pbx))
pbx_builds = set(re.findall(r'CURRENT_PROJECT_VERSION = ([^;]+);', pbx))

if yml_mkt and pbx_mkts != {yml_mkt.group(1).strip()}:
    errors.append(f"MARKETING_VERSION mismatch: project.yml={yml_mkt.group(1).strip()} vs project.pbxproj={sorted(pbx_mkts)}")
if yml_build and pbx_builds != {yml_build.group(1).strip()}:
    errors.append(f"CURRENT_PROJECT_VERSION mismatch: project.yml={yml_build.group(1).strip()} vs project.pbxproj={sorted(pbx_builds)}")

# 3. Plist XML well-formedness
plists = [
    os.path.join(ios_root, "Info.plist"),
    os.path.join(ios_root, "ExportOptions.plist"),
    os.path.join(ios_root, "WatchMyCalories", "WatchMyCalories.entitlements"),
    os.path.join(ios_root, "WatchMyCalories", "PrivacyInfo.xcprivacy"),
]
for plist_path in plists:
    if not os.path.exists(plist_path):
        errors.append(f"Missing required plist: {os.path.relpath(plist_path, root)}")
        continue
    try:
        with open(plist_path, "rb") as pf:
            plistlib.load(pf)
    except Exception as exc:
        errors.append(f"Invalid plist {os.path.relpath(plist_path, root)}: {exc}")

# 4. Secret & AdMob hygiene
xcconfig_path = os.path.join(root, "Ads", "AdMob-iOS.xcconfig")
with open(xcconfig_path, "r", encoding="utf-8") as f:
    xcconfig = f.read()

for line_no, line in enumerate(xcconfig.splitlines(), 1):
    stripped = line.strip()
    if not stripped or stripped.startswith("//") or stripped.startswith("#"):
        continue
    m_admob = re.search(r'ca-app-pub-(\d+)[~/]', stripped)
    if m_admob and m_admob.group(1) != "3940256099942544":
        errors.append(f"Ads/AdMob-iOS.xcconfig:{line_no}: non-test AdMob publisher ID committed")
    m_key = re.match(r'^APP_BACKEND_API_KEY\s*=\s*(.+)$', stripped)
    if m_key and m_key.group(1).strip():
        errors.append(f"Ads/AdMob-iOS.xcconfig:{line_no}: APP_BACKEND_API_KEY must be empty in committed xcconfig")

# Scan Swift sources for accidentally hardcoded Google API keys or legacy client SDK usage
banned_patterns = [
    (re.compile(r'AIzaSy[0-9A-Za-z_-]{20,}'), "hardcoded Google API key"),
    (re.compile(r'\bGenerativeModel\s*\('), "client-side GenerativeModel SDK usage"),
]
for dirpath, _, filenames in os.walk(ios_root):
    if ".xcodeproj" in dirpath:
        continue
    for fn in filenames:
        if not fn.endswith(".swift"):
            continue
        fpath = os.path.join(dirpath, fn)
        with open(fpath, "r", encoding="utf-8") as sf:
            for line_no, line in enumerate(sf, 1):
                for pat, desc in banned_patterns:
                    if pat.search(line):
                        errors.append(f"{os.path.relpath(fpath, root)}:{line_no}: {desc}")

if errors:
    print("FAIL: iOS static hygiene check failed:")
    for err in errors:
        print(f"  - {err}")
    sys.exit(1)

print(
    f"OK: iOS hygiene passed ({len(expected_swift)} Swift files registered, "
    f"{len(obj_defs)} unique PBX objects, {len(plists)} valid plists, clean AdMob/secret config)."
)
PY
