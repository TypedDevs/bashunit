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

function test_tap_name_folds_line_breaks_to_spaces() {
  bashunit::reports::__tap_name_to_slot $'line one\nline two\rline three'

  assert_same 'line one line two line three' "$_BASHUNIT_REPORTS_TAP_NAME_OUT"
}

# Arguments: $1 - status, $2 - text, $3 - what the test printed
function _tap_result() {
  _BASHUNIT_REPORTS_TEST_NAMES=("Adds ('2', '3')")
  _BASHUNIT_REPORTS_TEST_STATUSES=("$1")
  _BASHUNIT_REPORTS_TEST_FAILURES=("$2")
  _BASHUNIT_REPORTS_TEST_OUTPUTS=("${3-}")
  bashunit::reports::print_tap_result 0
}

function test_tap_shows_the_lines_of_a_failure() {
  local text expected
  text=$'\033[31m✗ Failed\033[0m: Adds (\'2\', \'3\')\n    Expected\n      a\n      b\n'
  text=$text$'\n    to contain \'c\'\n    at a_test.sh:4'
  expected=$'not ok 1 - Adds (\'2\', \'3\')\n  ---\n  message: |\n    Expected\n      a\n      b\n'
  expected=$expected$'    \n    to contain \'c\'\n    at a_test.sh:4\n  output: |\n    ✗ Failed: a\n        text\n  ...'

  assert_same "$expected" "$(_tap_result failed "$text" $'✗ Failed: a\n    text')"
}

function test_tap_shows_the_label_of_a_failed_assertion() {
  assert_same $'not ok 1 - Adds (\'2\', \'3\')\n  ---\n  message: |\n    is ready\n    Expected 1\n  ...' \
    "$(_tap_result failed $'✗ Failed: is ready\n    Expected 1')"
}

# YAML refuses control characters. Perl, which reads TAP for prove, needs a line without spaces
# at the start of a block, and spaces on an empty line.
function test_tap_writes_odd_texts_as_valid_yaml() {
  assert_same $'not ok 1 - Adds (\'2\', \'3\')\n  ---\n  message: |\n    one\ttab\n    \n      end\n  ...' \
    "$(_tap_result failed $'\none\ttab\r\n\n  end\b\302\205')"
  assert_same $'not ok 1 - Adds (\'2\', \'3\')\n  ---\n  message: "  a \\"b\\"\\n\\tC:\\\\x"\n  ...' \
    "$(_tap_result failed $'      a "b"\n\tC:\\x')"
  assert_same $'not ok 1 - Adds (\'2\', \'3\')\n  ---\n  ...' "$(_tap_result failed "")"
}

function test_tap_shows_other_results_on_one_line() {
  assert_same "ok 1 - Adds ('2', '3')" "$(_tap_result passed "")"
  assert_same "ok 1 - Adds ('2', '3')" "$(_tap_result snapshot "")"
  assert_same "ok 1 - Adds ('2', '3') # SKIP" "$(_tap_result skipped "")"
  assert_same "ok 1 - Adds ('2', '3') # SKIP needs    jq 1.6" "$(_tap_result skipped $'needs    jq\n1.6')"
  assert_same "ok 1 - Adds ('2', '3') # TODO in May" "$(_tap_result incomplete "in May")"
  assert_same "ok 1 - Adds ('2', '3') # SKIP risky (no assertions)" "$(_tap_result risky "")"
}
