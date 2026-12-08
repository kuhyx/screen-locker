#!/usr/bin/env bash
# Runs one bucket of the Flutter app's test files, so one build-slot call holds the slot for a bounded time.
#
# Why: a whole-suite `flutter test` (~1450 tests, 213 files) held a build slot for more than 60 s, and the
# 60 s per-call limit cuts it off. Test files are split round-robin in sorted order into N buckets of
# whole files, so each bucket compiles its own files and nothing is run twice.
#
# Usage (from the repo root):
#   scripts/flutter_test_shard.sh I/N      run bucket I (0-based) of N
#   scripts/flutter_test_shard.sh --count  print the number of test files
set -euo pipefail

APP_DIR="stronglift_replacement/workout_app"

list_files() {
  (cd "$APP_DIR" && git ls-files -- 'test/*_test.dart' | LC_ALL=C sort)
}

if [[ ${1:-} == --count ]]; then
  list_files | wc -l
  exit 0
fi

[[ ${1:-} =~ ^([0-9]+)/([1-9][0-9]*)$ ]] || { echo "usage: $0 I/N | --count" >&2; exit 2; }
index=${BASH_REMATCH[1]}
total=${BASH_REMATCH[2]}
(( index < total )) || { echo "shard index $index is not below $total" >&2; exit 2; }

mapfile -t files < <(list_files | awk -v i="$index" -v n="$total" '(NR - 1) % n == i')
(( ${#files[@]} > 0 )) || { echo "shard $index/$total has no test files" >&2; exit 2; }
echo "shard $index/$total: ${#files[@]} test files"

# env -u GIT_*: the flutter tool must not read this repository as its SDK (see check_flutter_coverage.sh).
cd "$APP_DIR"
exec env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE \
  flutter test --concurrency="${TODOIMPL_TEST_JOBS:-4}" "${files[@]}"
