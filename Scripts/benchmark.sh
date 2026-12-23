#!/bin/bash
# Measures what CbarDuo's windows cost, at release speed. Windows open by
# themselves for about two minutes; leave the Mac alone meanwhile.
#
#   Scripts/benchmark.sh [test1Popover|test2Settings|test3Memory|test4WidgetGlass ...]
#
# The other tests need debug-only helpers, so this builds a copy of the project
# that holds only the benchmark. Results are comparable on the same Mac only.
set -euo pipefail

PROJECT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="${CBARDUO_BENCHMARK_DIR:-$(getconf DARWIN_USER_TEMP_DIR)cbarduo-benchmark}"
mkdir -p "$WORK/source"
rsync -a --delete --exclude .git --exclude build --exclude DerivedData --exclude release --exclude marketing "$PROJECT/" "$WORK/source/"
find "$WORK/source/CbarDuoTests" -name '*.swift' ! -name 'PerformanceBenchmark.swift' -delete
cd "$WORK/source"

echo "Building…"
if ! xcodebuild build-for-testing -project CbarDuo.xcodeproj -scheme CbarDuo -configuration Release \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath "$WORK/build" \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= ENABLE_HARDENED_RUNTIME=NO ENABLE_TESTABILITY=YES \
    > "$WORK/build.log" 2>&1; then
    grep "error:" "$WORK/build.log" >&2 || tail -20 "$WORK/build.log" >&2
    exit 1
fi

TESTS="$(ls -t "$WORK"/build/Build/Products/*.xctestrun | head -1)"
run() {
    rm -rf "$WORK/results.xcresult"
    xcodebuild test-without-building -xctestrun "$TESTS" -destination 'platform=macOS,arch=arm64' \
        -resultBundlePath "$WORK/results.xcresult" -only-testing:"CbarDuoTests/PerformanceBenchmark/$1" > "$WORK/run.log" 2>&1
}

# The first launch of a new build uses more memory than any later one.
run test3Memory || true
export TEST_RUNNER_CBARDUO_BENCHMARK=1

# Each scene gets a fresh start, so none is measured with another's leftovers.
[ $# -gt 0 ] || set -- test1Popover test2Settings test3Memory test4WidgetGlass
for scene in "$@"; do
    echo "== $scene"
    if ! run "$scene"; then
        grep "error:" "$WORK/run.log" >&2 || true
        echo "$scene failed; see $WORK/run.log" >&2
        exit 1
    fi
    sed -n 's/^BENCHMARK //p' "$WORK/run.log"
done
