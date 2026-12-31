#!/usr/bin/env bash
set -euo pipefail

# The time of a run needs a descriptor, and a run over many files could be out of them. With less
# than 60 files, that does not show.

function set_up_before_script() {
  BASHUNIT_BIN="$(pwd)/bashunit"
  FILE_COUNT=80
}

function set_up() {
  WORKDIR="$(bashunit::temp_dir many_files)"
  local i=1
  while [ "$i" -le "$FILE_COUNT" ]; do
    printf 'function test_n%s() { assert_same 1 1; }\n' "$i" >"$WORKDIR/n${i}_test.sh"
    i=$((i + 1))
  done
}

function test_a_run_over_many_files_reports_a_real_total_runtime() {
  local output
  output=$("$BASHUNIT_BIN" --no-parallel --skip-env-file "$WORKDIR" 2>&1) || true

  assert_contains "$FILE_COUNT passed" "$output"
  assert_not_contains "Time taken: 0ms" "$output"
  # Only these lines on stderr would show the failure.
  assert_not_contains "Bad file descriptor" "$output"
  assert_not_contains "Broken pipe" "$output"
}
