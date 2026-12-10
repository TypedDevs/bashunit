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

# === HTML report generation tests ===

function test_generate_report_html_creates_valid_html_structure() {
  _mock_state_functions
  BASHUNIT_REPORT_HTML="report.html"

  bashunit::reports::add_test "test.sh" "test_one" "100" "2" "passed"
  bashunit::reports::generate_report_html "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_contains '<!DOCTYPE html>' "$content"
  assert_contains '<html lang="en">' "$content"
  assert_contains '</html>' "$content"
  assert_contains '<title>Test Report</title>' "$content"
}

function test_generate_report_html_includes_summary_table() {
  _mock_state_functions
  BASHUNIT_REPORT_HTML="report.html"

  bashunit::reports::add_test "test.sh" "test_one" "100" "2" "passed"
  bashunit::reports::generate_report_html "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_contains '<h1>Test Report</h1>' "$content"
  assert_contains '<th>Total Tests</th>' "$content"
  assert_contains '<th>Passed</th>' "$content"
  assert_contains '<th>Failed</th>' "$content"
  assert_contains '<td>5</td>' "$content"
}

function test_generate_report_html_groups_tests_by_file() {
  _mock_state_functions
  BASHUNIT_REPORT_HTML="report.html"

  bashunit::reports::add_test "file_a.sh" "test_one" "100" "2" "passed"
  bashunit::reports::add_test "file_b.sh" "test_two" "200" "3" "failed"
  bashunit::reports::generate_report_html "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_contains '<h2>File: file_a.sh</h2>' "$content"
  assert_contains '<h2>File: file_b.sh</h2>' "$content"
}

function test_generate_report_html_applies_status_css_classes() {
  _mock_state_functions
  BASHUNIT_REPORT_HTML="report.html"

  bashunit::reports::add_test "test.sh" "test_passed" "100" "2" "passed"
  bashunit::reports::add_test "test.sh" "test_failed" "100" "2" "failed"
  bashunit::reports::add_test "test.sh" "test_skipped" "100" "2" "skipped"
  bashunit::reports::generate_report_html "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_contains '<tr class="passed">' "$content"
  assert_contains '<tr class="failed">' "$content"
  assert_contains '<tr class="skipped">' "$content"
}
