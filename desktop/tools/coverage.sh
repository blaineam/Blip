#!/bin/sh
# Line coverage of the workspace's tests, on whatever system runs it (Windows and Linux CI each
# measure their own native code). Needs cargo-llvm-cov. BLIP_COVERAGE_FLOOR is the minimum.
#   sh tools/coverage.sh
set -eu
cd "$(dirname "$0")/.."
mkdir -p target
report=target/coverage-summary.txt
# strings.rs is generated from the string catalogs.
status=0
cargo llvm-cov --locked --workspace --summary-only --ignore-filename-regex 'strings\.rs' \
    --fail-under-lines "${BLIP_COVERAGE_FLOOR:-0}" -- --test-threads 1 >"$report" || status=$?
cat "$report"
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
    { echo '```'; cat "$report"; echo '```'; } >>"$GITHUB_STEP_SUMMARY"
fi
exit "$status"
