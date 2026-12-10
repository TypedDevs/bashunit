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

# === JUnit XML generation tests ===

function test_generate_junit_xml_creates_valid_xml_header() {
  _mock_state_functions
  BASHUNIT_LOG_JUNIT="report.xml"

  bashunit::reports::add_test "test.sh" "test_one" "100" "2" "passed"
  bashunit::reports::generate_junit_xml "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_contains '<?xml version="1.0" encoding="UTF-8"?>' "$content"
  assert_contains '<testsuites name="bashunit"' "$content"
  assert_contains '</testsuites>' "$content"
}

function test_generate_junit_xml_includes_testsuite_attributes() {
  _mock_state_functions
  BASHUNIT_LOG_JUNIT="report.xml"

  bashunit::reports::add_test "test.sh" "test_one" "100" "2" "passed"
  bashunit::reports::generate_junit_xml "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  # One suite per test file; the counts derive from the recorded rows, not the
  # global state counters (#1016).
  assert_contains '<testsuite name="test.sh" tests="1" failures="0" skipped="0" errors="0"' "$content"
  assert_contains '<testsuites name="bashunit" tests="1" failures="0" skipped="0" errors="0"' "$content"
  assert_contains 'time="0.100"' "$content"
}

function test_generate_junit_xml_includes_testcase_elements() {
  _mock_state_functions
  BASHUNIT_LOG_JUNIT="report.xml"

  bashunit::reports::add_test "my_test.sh" "test_example" "500" "3" "passed"
  bashunit::reports::generate_junit_xml "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_contains '<testcase classname="my_test" name="test_example"' "$content"
  assert_contains 'file="my_test.sh"' "$content"
  assert_contains 'time="0.500"' "$content"
  assert_not_contains 'status=' "$content"
  assert_not_contains 'assertions=' "$content"
}

function test_generate_junit_xml_passed_has_no_children() {
  _mock_state_functions
  BASHUNIT_LOG_JUNIT="report.xml"

  bashunit::reports::add_test "test.sh" "test_ok" "200" "1" "passed"
  bashunit::reports::generate_junit_xml "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_not_contains '<failure' "$content"
  assert_not_contains '<skipped' "$content"
}

function test_generate_junit_xml_skipped_testcase() {
  _mock_state_functions
  BASHUNIT_LOG_JUNIT="report.xml"

  bashunit::reports::add_test "test.sh" "test_skip" "0" "0" "skipped"
  bashunit::reports::generate_junit_xml "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_contains '<skipped/>' "$content"
  assert_not_contains '<failure' "$content"
}

function test_generate_junit_xml_incomplete_testcase() {
  _mock_state_functions
  BASHUNIT_LOG_JUNIT="report.xml"

  bashunit::reports::add_test "test.sh" "test_todo" "0" "0" "incomplete"
  bashunit::reports::generate_junit_xml "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_contains '<skipped message="Test incomplete"/>' "$content"
  assert_not_contains '<failure' "$content"
}

function test_generate_junit_xml_failure_message_carries_the_real_reason() {
  _mock_state_functions
  BASHUNIT_LOG_JUNIT="report.xml"

  local failure_msg="Assertion failed: expected 42 but got 0"
  bashunit::reports::add_test "test_fail.sh" "test_failure" "1000" "5" "failed" "$failure_msg"
  bashunit::reports::generate_junit_xml "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_contains "<failure message=\"$failure_msg\" type=\"AssertionFailed\">" "$content"
  assert_contains "$failure_msg</failure>" "$content"
  assert_not_contains 'message="Test failed"' "$content"
}

function test_generate_junit_xml_failure_element_with_xml_escaping() {
  _mock_state_functions
  BASHUNIT_LOG_JUNIT="report.xml"

  local failure_msg='Expected "value1" & "value2" to be > other'
  bashunit::reports::add_test "test_fail.sh" "test_xml_escape" "500" "2" "failed" "$failure_msg"
  bashunit::reports::generate_junit_xml "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  # Verify XML escaping is applied
  assert_contains 'Expected &quot;value1&quot; &amp; &quot;value2&quot; to be &gt; other</failure>' "$content"
}

function test_generate_junit_xml_strips_ansi_color_codes() {
  _mock_state_functions
  BASHUNIT_LOG_JUNIT="report.xml"

  local msg
  msg=$(printf 'expected \033[32mgreen\033[0m got \033[31mred\033[0m')
  bashunit::reports::add_test "test_fail.sh" "test_color" "100" "1" "failed" "$msg"
  bashunit::reports::generate_junit_xml "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_contains 'expected green got red' "$content"
  assert_not_contains $'\033[' "$content"
}

function test_generate_junit_xml_flaky_testcase() {
  _mock_state_functions
  BASHUNIT_LOG_JUNIT="report.xml"

  bashunit::reports::add_test "test.sh" "test_flaky" "10" "1" "flaky" "expected 1 got 2" "2"
  bashunit::reports::generate_junit_xml "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_contains "<flakyFailure" "$content"
  assert_contains "expected 1 got 2" "$content"
  # It passed, so it must not register as a failure.
  assert_not_contains "<failure" "$content"
}
