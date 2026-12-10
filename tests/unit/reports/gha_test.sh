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

# === GitHub Actions log generation tests ===

function test_generate_gha_log_emits_error_for_failed_test() {
  _mock_state_functions
  BASHUNIT_LOG_GHA="gha.log"

  bashunit::reports::add_test "tests/foo_test.sh" "test_fail" "100" "1" "failed" "expected 1 got 2"
  bashunit::reports::generate_gha_log "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_contains '::error file=tests/foo_test.sh' "$content"
  assert_contains 'title=test_fail' "$content"
  assert_contains 'expected 1 got 2' "$content"
}

function test_generate_gha_log_emits_warning_for_risky_test() {
  _mock_state_functions
  BASHUNIT_LOG_GHA="gha.log"

  bashunit::reports::add_test "tests/foo_test.sh" "test_risky" "10" "0" "risky"
  bashunit::reports::generate_gha_log "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_contains '::warning file=tests/foo_test.sh' "$content"
  assert_contains 'title=test_risky' "$content"
  assert_contains 'no assertions' "$content"
}

function test_generate_gha_log_emits_notice_for_incomplete_test() {
  _mock_state_functions
  BASHUNIT_LOG_GHA="gha.log"

  bashunit::reports::add_test "tests/foo_test.sh" "test_incomplete" "0" "0" "incomplete"
  bashunit::reports::generate_gha_log "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_contains '::notice file=tests/foo_test.sh' "$content"
  assert_contains 'title=test_incomplete' "$content"
}

function test_generate_gha_log_skips_passed_test() {
  _mock_state_functions
  BASHUNIT_LOG_GHA="gha.log"

  bashunit::reports::add_test "tests/foo_test.sh" "test_ok" "100" "1" "passed"
  bashunit::reports::generate_gha_log "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_empty "$content"
}

function test_generate_gha_log_skips_skipped_test() {
  _mock_state_functions
  BASHUNIT_LOG_GHA="gha.log"

  bashunit::reports::add_test "tests/foo_test.sh" "test_skip" "0" "0" "skipped"
  bashunit::reports::generate_gha_log "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_empty "$content"
}

function test_generate_gha_log_includes_line_when_location_known() {
  _mock_state_functions
  BASHUNIT_LOG_GHA="gha.log"
  _BASHUNIT_TEST_LOCATION="tests/foo_test.sh:42"

  bashunit::reports::add_test "tests/foo_test.sh" "test_fail" "100" "1" "failed" "boom"
  bashunit::reports::generate_gha_log "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_contains '::error file=tests/foo_test.sh,line=42,title=test_fail' "$content"
}

function test_print_gha_annotations_failed_only_to_stdout() {
  _mock_state_functions
  BASHUNIT_LOG_GHA="gha.log"

  bashunit::reports::add_test "tests/foo_test.sh" "test_ok" "100" "1" "passed"
  bashunit::reports::add_test "tests/foo_test.sh" "test_bad" "100" "1" "failed" "boom"
  bashunit::reports::add_test "tests/foo_test.sh" "test_risky" "10" "0" "risky"

  local output
  output=$(bashunit::reports::print_gha_annotations failed-only)

  assert_contains '::error file=tests/foo_test.sh' "$output"
  assert_not_contains '::warning' "$output"
  assert_not_contains 'test_risky' "$output"
}

# The encoder writes %25 first so its own escapes stay literal, and on Bash 3.0
# that substitution silently did nothing: `${text//%/%25}` reads the `%` after
# `//` as the anchor-to-end form, so the replacement was appended and the text
# left unencoded (#1121).
function test_gha_annotation_percent_encodes_a_percent_sign() {
  _mock_state_functions
  BASHUNIT_LOG_GHA="gha.log"

  bashunit::reports::add_test "tests/foo_test.sh" "test_bad" "100" "1" "failed" \
    "coverage 80% -> 90%"

  local output
  output=$(bashunit::reports::print_gha_annotations failed-only)

  assert_contains "coverage 80%25 -> 90%25" "$output"
  assert_not_contains "80% " "$output"
}

function test_generate_gha_log_encodes_newlines_in_message() {
  _mock_state_functions
  BASHUNIT_LOG_GHA="gha.log"

  local msg
  msg=$(printf 'line one\nline two')
  bashunit::reports::add_test "tests/foo_test.sh" "test_multi" "100" "1" "failed" "$msg"
  bashunit::reports::generate_gha_log "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_contains 'line one%0Aline two' "$content"
  assert_not_contains 'line one
line two' "$content"
}

function test_generate_gha_log_strips_ansi_color_codes() {
  _mock_state_functions
  BASHUNIT_LOG_GHA="gha.log"

  local msg
  msg=$(printf 'expected \033[32mgreen\033[0m got \033[31mred\033[0m')
  bashunit::reports::add_test "tests/foo_test.sh" "test_color" "100" "1" "failed" "$msg"
  bashunit::reports::generate_gha_log "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_contains 'expected green got red' "$content"
  assert_not_contains $'\033[' "$content"
}

function test_gha_annotates_a_flaky_test_as_a_warning() {
  _mock_state_functions
  BASHUNIT_LOG_GHA="log-gha.txt"

  bashunit::reports::add_test "test.sh" "test_flaky" "10" "1" "flaky" "boom" "2"

  local content
  content=$(bashunit::reports::print_gha_annotations)

  assert_contains "::warning" "$content"
  assert_contains "only after 2 retries" "$content"
}
