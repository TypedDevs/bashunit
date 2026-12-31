#!/usr/bin/env bash
set -euo pipefail

function set_up_before_script() {
  TEST_FILE="tests/acceptance/fixtures/tests_path/a_test.sh"
}

function test_bashunit_fails_when_the_bootstrap_file_is_missing() {
  local ec=0
  local output
  output=$(./bashunit --env definitely_missing_bootstrap.sh "$TEST_FILE" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "definitely_missing_bootstrap.sh" "$output"
}

function test_bashunit_fails_when_the_bootstrap_file_is_missing_via_boot_alias() {
  local ec=0
  local output
  output=$(./bashunit --boot definitely_missing_bootstrap.sh "$TEST_FILE" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
}

function test_bashunit_fails_when_a_report_path_is_not_writable() {
  local ec=0
  local output
  output=$(run_bashunit --report-json /nope/dir/out.json "$TEST_FILE" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "/nope/dir/out.json" "$output"
}

function test_bashunit_fails_when_a_junit_report_path_is_not_writable() {
  local ec=0
  local output
  output=$(run_bashunit --log-junit /nope/dir/out.xml "$TEST_FILE" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
}

function test_bashunit_fails_when_seed_is_not_a_number() {
  local ec=0
  local output
  output=$(run_bashunit --seed abc "$TEST_FILE" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "--seed" "$output"
}

# A path that does not exist is a typo, and not a selection without tests.
function test_bashunit_names_a_test_path_that_does_not_exist() {
  local ec=0
  local output
  output=$(run_bashunit definitely/not/here 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "definitely/not/here" "$output"
  assert_not_contains "No tests found" "$output"
}

function test_bashunit_names_a_missing_path_among_several() {
  local ec=0
  local output
  output=$(run_bashunit "$TEST_FILE" definitely/not/here 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "definitely/not/here" "$output"
}

function test_bashunit_still_reports_no_tests_found_for_an_empty_directory() {
  local empty_dir
  empty_dir="$(bashunit::temp_dir)"

  local ec=0
  local output
  output=$(run_bashunit "$empty_dir" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "No tests found" "$output"
}

# Without a match, the shell passes the pattern as it is. That is no typo.
function test_bashunit_still_reports_no_tests_found_for_a_glob_matching_nothing() {
  local ec=0
  local output
  output=$(run_bashunit 'tests/acceptance/fixtures/tests_path/zz*_test.sh' 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "No tests found" "$output"
}

function test_bashunit_still_accepts_an_existing_bootstrap_file() {
  local boot_file
  boot_file="$(bashunit::temp_file)"
  printf 'export BASHUNIT_TEST_BOOTSTRAP_MARKER=loaded\n' >"$boot_file"

  local ec=0
  local output
  output=$(./bashunit --env "$boot_file" "$TEST_FILE" 2>&1) || ec=$?

  assert_successful_code "" "" "$ec"
  assert_contains "All tests passed" "$output"
}

function test_bashunit_still_writes_a_report_to_a_writable_path() {
  local report_dir
  report_dir="$(bashunit::temp_dir)"

  local ec=0
  local output
  output=$(run_bashunit --report-json "$report_dir/out.json" "$TEST_FILE" 2>&1) || ec=$?

  assert_successful_code "" "" "$ec"
  assert_file_exists "$report_dir/out.json"
}
