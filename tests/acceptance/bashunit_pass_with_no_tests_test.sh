#!/usr/bin/env bash
set -euo pipefail

# A run without tests fails, because that is usually a typo. A part of a CI matrix can be empty
# on purpose, and this flag is for it. jest and vitest call it the same.

function set_up() {
  WORKDIR="$(bashunit::temp_dir pass_with_no_tests)"
  mkdir -p "$WORKDIR/empty_dir"
}

function test_an_empty_selection_still_fails_by_default() {
  local ec=0
  local output
  output=$(run_bashunit --no-parallel "$WORKDIR/empty_dir" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "No tests found" "$output"
}

function test_pass_with_no_tests_makes_an_empty_selection_succeed() {
  local ec=0
  local output
  output=$(run_bashunit --no-parallel \
    --pass-with-no-tests "$WORKDIR/empty_dir" 2>&1) || ec=$?

  assert_successful_code "" "" "$ec"
  # Still says what happened: the flag changes the verdict, not the report.
  assert_contains "No tests found" "$output"
}

function test_pass_with_no_tests_covers_an_empty_shard() {
  local ec=0
  local output
  output=$(run_bashunit --no-parallel --pass-with-no-tests \
    --shard 4/4 tests/acceptance/fixtures/tests_path/a_test.sh 2>&1) || ec=$?

  assert_successful_code "" "" "$ec"
}

function test_pass_with_no_tests_covers_a_filter_matching_nothing() {
  local ec=0
  local output
  output=$(run_bashunit --no-parallel --pass-with-no-tests \
    --filter definitely_no_such_test tests/acceptance/fixtures/tests_path 2>&1) || ec=$?

  assert_successful_code "" "" "$ec"
}

# A path that does not exist is still a typo.
function test_pass_with_no_tests_does_not_excuse_a_missing_path() {
  local ec=0
  local output
  output=$(run_bashunit --no-parallel \
    --pass-with-no-tests "$WORKDIR/definitely_not_here" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "no such path" "$output"
}

function test_pass_with_no_tests_does_not_hide_a_failing_test() {
  printf 'function test_nope() { assert_same 1 2; }\n' >"$WORKDIR/f_test.sh"

  local ec=0
  local output
  output=$(run_bashunit --no-parallel \
    --pass-with-no-tests "$WORKDIR/f_test.sh" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "1 failed" "$output"
}
