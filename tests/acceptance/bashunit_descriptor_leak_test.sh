#!/usr/bin/env bash
set -euo pipefail

# Bash 3 closes the descriptor of a `< <(...)` only at the top level or after it has started
# a program. The loop over the files is in a function, so one per file adds up. At the limit,
# the run executes no tests any more and still exits with 0.

function set_up_before_script() {
  BASHUNIT_BIN="$(pwd)/bashunit"
  FILE_COUNT=120
  FD_LIMIT=120
}

function set_up() {
  WORKDIR="$(bashunit::temp_dir descriptor_leak)"
  local i=1
  while [ "$i" -le "$FILE_COUNT" ]; do
    printf 'function test_d%s() { assert_same 1 1; }\n' "$i" >"$WORKDIR/d${i}_test.sh"
    i=$((i + 1))
  done
}

# Counting open descriptors differs between systems, so the test sets a low limit.
function test_a_sequential_run_does_not_leak_a_descriptor_per_file() {
  local output
  output=$(
    ulimit -n "$FD_LIMIT" 2>/dev/null || true
    "$BASHUNIT_BIN" --no-parallel --skip-env-file "$WORKDIR" 2>&1
  ) || true

  assert_contains "$FILE_COUNT passed" "$output"
  assert_not_contains "risky" "$output"
}

# The same for the paths on the command line: `make test` passes each file by its name.
function test_explicit_file_arguments_do_not_leak_a_descriptor_each() {
  local output
  output=$(
    cd "$WORKDIR"
    ulimit -n "$FD_LIMIT" 2>/dev/null || true
    "$BASHUNIT_BIN" --no-parallel --skip-env-file ./*_test.sh 2>&1
  ) || true

  assert_contains "$FILE_COUNT passed" "$output"
  assert_not_contains "risky" "$output"
}
