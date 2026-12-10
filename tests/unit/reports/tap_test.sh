#!/usr/bin/env bash

# shellcheck disable=SC2034,SC2329 # Mock functions are invoked indirectly

function set_up_before_script() {
  _TEMP_OUTPUT_FILE=""
}

function set_up() {
  # Reset all report arrays before each test
  _BASHUNIT_REPORTS_TEST_FILES=()
  _BASHUNIT_REPORTS_TEST_NAMES=()
  _BASHUNIT_REPORTS_TEST_STATUSES=()
  _BASHUNIT_REPORTS_TEST_DURATIONS=()
  _BASHUNIT_REPORTS_TEST_ASSERTIONS=()
  _BASHUNIT_REPORTS_TEST_FAILURES=()
  _BASHUNIT_REPORTS_TEST_LINES=()
  _BASHUNIT_REPORTS_TEST_RETRIES=()
  _BASHUNIT_REPORTS_TEST_OUTPUTS=()
  _BASHUNIT_REPORTS_CURRENT_OUTPUT=""
  _BASHUNIT_TEST_LOCATION=""

  # Unset report env vars by default
  unset BASHUNIT_LOG_JUNIT
  unset BASHUNIT_REPORT_HTML
  unset BASHUNIT_LOG_GHA
  unset BASHUNIT_REPORT_TAP

  # These tests ask whether a *file* report was configured. Stdout annotations
  # and the Markdown step summary are two further reasons to collect rows, and
  # both switch themselves on inside GitHub Actions, so pin them off to keep the
  # answer independent of the ambient CI environment.
  export BASHUNIT_GHA_ANNOTATIONS=never
  unset GITHUB_STEP_SUMMARY
  unset BASHUNIT_REPORT_MD

  # Create temp file for output tests
  _TEMP_OUTPUT_FILE=$(mktemp)
}

function tear_down() {
  # Clean up temp files
  [[ -n "$_TEMP_OUTPUT_FILE" && -f "$_TEMP_OUTPUT_FILE" ]] && rm -f "$_TEMP_OUTPUT_FILE"

  # Restore env vars
  unset BASHUNIT_LOG_JUNIT
  unset BASHUNIT_REPORT_HTML
  unset BASHUNIT_LOG_GHA
  unset BASHUNIT_GHA_ANNOTATIONS
  unset BASHUNIT_REPORT_MD
}

# Mock functions for report generation tests
function _mock_state_functions() {
  function bashunit::state::get_tests_passed() { echo "5"; }
  function bashunit::state::get_tests_skipped() { echo "1"; }
  function bashunit::state::get_tests_incomplete() { echo "2"; }
  function bashunit::state::get_tests_snapshot() { echo "1"; }
  function bashunit::state::get_tests_failed() { echo "1"; }
  function bashunit::clock::total_runtime_in_milliseconds() { echo "1234"; }
}

function test_generate_report_tap_creates_valid_header_and_plan() {
  _mock_state_functions
  BASHUNIT_REPORT_TAP="report.tap"

  bashunit::reports::add_test "test.sh" "test_one" "100" "2" "passed"
  bashunit::reports::add_test "test.sh" "test_two" "100" "2" "passed"
  bashunit::reports::generate_report_tap "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_contains "TAP version 13" "$content"
  assert_contains "1..2" "$content"
}

function test_generate_report_tap_ok_for_passed_test() {
  _mock_state_functions
  BASHUNIT_REPORT_TAP="report.tap"

  bashunit::reports::add_test "test.sh" "test_one" "100" "2" "passed"
  bashunit::reports::generate_report_tap "$_TEMP_OUTPUT_FILE"

  assert_contains "ok 1 - test_one" "$(cat "$_TEMP_OUTPUT_FILE")"
}

# TAP reads an unescaped `#` as the start of a directive, so a passing test
# named "check # SKIP me" was reported as skipped and disappeared from the
# count on any dashboard consuming the file (#1119).
function test_generate_report_tap_escapes_a_hash_in_the_test_name() {
  _mock_state_functions
  BASHUNIT_REPORT_TAP="report.tap"

  bashunit::reports::add_test "test.sh" "check # SKIP me" "100" "2" "passed"
  bashunit::reports::generate_report_tap "$_TEMP_OUTPUT_FILE"

  assert_contains 'ok 1 - check \# SKIP me' "$(cat "$_TEMP_OUTPUT_FILE")"
}

# A directive bashunit itself emits comes after the description and must stay
# readable as one.
function test_generate_report_tap_keeps_its_own_skip_directive_unescaped() {
  _mock_state_functions
  BASHUNIT_REPORT_TAP="report.tap"

  bashunit::reports::add_test "test.sh" "test_one" "100" "2" "skipped"
  bashunit::reports::generate_report_tap "$_TEMP_OUTPUT_FILE"

  assert_contains "ok 1 - test_one # SKIP" "$(cat "$_TEMP_OUTPUT_FILE")"
}

function test_generate_report_tap_escapes_a_backslash_before_the_hash() {
  _mock_state_functions
  BASHUNIT_REPORT_TAP="report.tap"

  bashunit::reports::add_test "test.sh" 'path\to # thing' "100" "2" "passed"
  bashunit::reports::generate_report_tap "$_TEMP_OUTPUT_FILE"

  assert_contains 'ok 1 - path\\to \# thing' "$(cat "$_TEMP_OUTPUT_FILE")"
}

function test_generate_report_tap_not_ok_for_failed_test() {
  _mock_state_functions
  BASHUNIT_REPORT_TAP="report.tap"

  bashunit::reports::add_test "test.sh" "test_bad" "100" "2" "failed" "expected 1 got 2"
  bashunit::reports::generate_report_tap "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_contains "not ok 1 - test_bad" "$content"
  assert_contains "expected 1 got 2" "$content"
}

function test_generate_report_tap_skip_directive_for_skipped_test() {
  _mock_state_functions
  BASHUNIT_REPORT_TAP="report.tap"

  bashunit::reports::add_test "test.sh" "test_skip" "0" "0" "skipped"
  bashunit::reports::generate_report_tap "$_TEMP_OUTPUT_FILE"

  assert_contains "ok 1 - test_skip # SKIP" "$(cat "$_TEMP_OUTPUT_FILE")"
}

function test_generate_report_tap_todo_directive_for_incomplete_test() {
  _mock_state_functions
  BASHUNIT_REPORT_TAP="report.tap"

  bashunit::reports::add_test "test.sh" "test_todo" "0" "0" "incomplete"
  bashunit::reports::generate_report_tap "$_TEMP_OUTPUT_FILE"

  assert_contains "ok 1 - test_todo # TODO" "$(cat "$_TEMP_OUTPUT_FILE")"
}

function test_generate_report_tap_strips_ansi_color_codes() {
  _mock_state_functions
  BASHUNIT_REPORT_TAP="report.tap"

  local msg
  msg=$(printf 'expected \033[32mgreen\033[0m got \033[31mred\033[0m')
  bashunit::reports::add_test "test.sh" "test_color" "100" "1" "failed" "$msg"
  bashunit::reports::generate_report_tap "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_contains 'expected green got red' "$content"
  assert_not_contains $'\033[' "$content"
}

function test_generate_report_tap_marks_a_flaky_test_as_todo() {
  _mock_state_functions
  BASHUNIT_REPORT_TAP="report.tap"

  bashunit::reports::add_test "test.sh" "test_flaky" "10" "1" "flaky" "boom" "2"
  bashunit::reports::generate_report_tap "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_contains "ok 1 - test_flaky # TODO flaky (retried 2/" "$content"
}

function test_tap_description_folds_line_breaks_to_spaces() {
  local description=$'line one\nline two\rline three'
  assert_same 'line one line two line three' \
    "$(bashunit::reports::__tap_description "$description")"
}
