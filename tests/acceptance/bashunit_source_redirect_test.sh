#!/usr/bin/env bash
set -euo pipefail

# When the scratch folder of the run is missing, `source file 2>error` fails because of the
# redirect. That is no failure of the file, and it has to run.

# The first file deletes the folder while it loads.
function test_a_file_still_runs_when_the_run_scratch_dir_disappeared() {
  local dir
  dir="$(bashunit::temp_dir)"
  printf '%s\n' 'rm -rf "$_BASHUNIT_RUN_OUTPUT_DIR"
function test_removes_the_scratch_dir() { assert_same 1 1; }' >"$dir/a_killer_test.sh"
  printf '%s\n' 'function test_runs_after_the_scratch_dir_went_away() { assert_same 2 2; }' \
    >"$dir/b_victim_test.sh"

  local output code=0
  output="$(run_bashunit --no-parallel \
    "$dir/a_killer_test.sh" "$dir/b_victim_test.sh" 2>&1)" || code=$?
  output="$(printf '%s' "$output" | strip_ansi)"

  assert_same 0 "$code"
  assert_contains "2 passed" "$output"
  assert_not_contains "Failed to source" "$output"
}

function test_the_disappearance_is_reported_once() {
  local dir
  dir="$(bashunit::temp_dir)"
  printf '%s\n' 'rm -rf "$_BASHUNIT_RUN_OUTPUT_DIR"
function test_removes_it() { assert_same 1 1; }' >"$dir/a_killer_test.sh"
  printf '%s\n' 'function test_runs_anyway() { assert_same 2 2; }' >"$dir/b_victim_test.sh"

  local output
  output="$(run_bashunit --no-parallel \
    "$dir/a_killer_test.sh" "$dir/b_victim_test.sh" 2>&1 || true)"
  output="$(printf '%s' "$output" | strip_ansi)"

  assert_contains "scratch directory" "$output"
  assert_contains "bashunit/run/" "$output"
}

function test_a_real_source_failure_is_still_reported() {
  local fixture
  fixture="$(bashunit::temp_file real_source_failure).sh"
  printf '%s\n' 'function test_never_runs() { assert_same 1 1; }
false' >"$fixture"

  local output code=0
  output="$(run_bashunit --no-parallel "$fixture" 2>&1)" || code=$?
  output="$(printf '%s' "$output" | strip_ansi)"

  assert_same 1 "$code"
  assert_contains "Failed to source" "$output"
}
