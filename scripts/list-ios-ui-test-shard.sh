#!/bin/bash
# Deterministically assigns iOS UI test classes across N shards using greedy
# Longest-Processing-Time (LPT) balancing by test method count, automatically
# excluding helper base classes and ParitySnapshotTests.
#
# Any new UI test file added under WatchMyCalories/WatchMyCaloriesUITests/ is
# automatically discovered and scheduled — zero manual shard list maintenance.
#
# Usage:
#   scripts/list-ios-ui-test-shard.sh <shard_index_1_based> <total_shards>
# Output:
#   One `-only-testing:WatchMyCaloriesUITests/<ClassName>` flag per line.
set -euo pipefail

if [ "$#" -ne 2 ]; then
    echo "Usage: $0 <shard_index_1_based> <total_shards>" >&2
    exit 2
fi

SHARD_INDEX="$1"
TOTAL_SHARDS="$2"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

python3 - "$ROOT" "$SHARD_INDEX" "$TOTAL_SHARDS" <<'PY'
import glob
import os
import re
import sys

root = sys.argv[1]
shard_index = int(sys.argv[2])
total_shards = int(sys.argv[3])

if shard_index < 1 or shard_index > total_shards:
    sys.exit(f"Invalid shard {shard_index}/{total_shards}")

excluded = {"WatchMyCaloriesUITestBase", "ParitySnapshotTests"}
ui_dir = os.path.join(root, "WatchMyCalories", "WatchMyCaloriesUITests")

classes = []
for path in sorted(glob.glob(os.path.join(ui_dir, "*.swift"))):
    name = os.path.splitext(os.path.basename(path))[0]
    if name in excluded:
        continue
    with open(path, "r", encoding="utf-8") as f:
        src = f.read()
    count = len(re.findall(r'\bfunc\s+test[A-Za-z0-9_]*\s*\(', src))
    if count > 0:
        classes.append((name, count))

# LPT balancing: sort descending by test count, then alphabetically for determinism.
classes.sort(key=lambda item: (-item[1], item[0]))

shard_loads = [0] * total_shards
shard_classes = [[] for _ in range(total_shards)]

for name, count in classes:
    lightest = min(range(total_shards), key=lambda idx: (shard_loads[idx], idx))
    shard_classes[lightest].append((name, count))
    shard_loads[lightest] += count

selected = sorted(shard_classes[shard_index - 1], key=lambda item: item[0])
total_selected_tests = sum(c for _, c in selected)
print(
    f"Shard {shard_index}/{total_shards}: {len(selected)} classes, {total_selected_tests} tests "
    f"({', '.join(f'{n}={c}' for n, c in selected)})",
    file=sys.stderr,
)

for name, _ in selected:
    print(f"-only-testing:WatchMyCaloriesUITests/{name}")
PY
