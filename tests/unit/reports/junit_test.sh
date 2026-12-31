#!/usr/bin/env bash

# shellcheck disable=SC2034 # The writers read these variables

function set_up() {
  isolate_report_state
}

function tear_down() {
  restore_report_state
}

# === JUnit XML generation tests ===

function test_generate_junit_xml_creates_valid_xml_header() {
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
  BASHUNIT_LOG_JUNIT="report.xml"

  bashunit::reports::add_test "test.sh" "test_ok" "200" "1" "passed"
  bashunit::reports::generate_junit_xml "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_not_contains '<failure' "$content"
  assert_not_contains '<skipped' "$content"
}

function test_generate_junit_xml_skipped_testcase() {
  BASHUNIT_LOG_JUNIT="report.xml"

  bashunit::reports::add_test "test.sh" "test_skip" "0" "0" "skipped"
  bashunit::reports::generate_junit_xml "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_contains '<skipped/>' "$content"
  assert_not_contains '<failure' "$content"
}

function test_generate_junit_xml_incomplete_testcase() {
  BASHUNIT_LOG_JUNIT="report.xml"

  bashunit::reports::add_test "test.sh" "test_todo" "0" "0" "incomplete"
  bashunit::reports::generate_junit_xml "$_TEMP_OUTPUT_FILE"

  local content
  content=$(cat "$_TEMP_OUTPUT_FILE")

  assert_contains '<skipped message="Test incomplete"/>' "$content"
  assert_not_contains '<failure' "$content"
}

function test_generate_junit_xml_failure_message_carries_the_real_reason() {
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
