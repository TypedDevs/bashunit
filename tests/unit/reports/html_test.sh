#!/usr/bin/env bash

# shellcheck disable=SC2034,SC2329 # Mock functions are invoked indirectly

function set_up() {
  isolate_report_state
}

function tear_down() {
  restore_report_state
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
