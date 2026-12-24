#!/usr/bin/env bash
set -euo pipefail

# A test can fail for several reasons. The console shows each of them, and a report has to
# as well, because for a pull request most people read nothing else.

function set_up() {
  DIR="$(bashunit::temp_dir report_failures)"
}

# Arguments: the lines of the test file
function _file() {
  printf '%s\n' "$@" >"$DIR/a_test.sh"
}

# Writes the JSON report into REPORT, with the file as a_test.sh.
function _run_json() {
  REPORT="$(run_bashunit --output json "$@" "$DIR/a_test.sh" 2>/dev/null)" || true
  REPORT="${REPORT//$DIR\//}"
}

# @data_provider provide_reports
function test_a_report_has_the_failed_assertion_beside_the_error() {
  _file 'function test_both() {' '  assert_same "first" "second"' '  no_such_command' '}'

  run_bashunit "$1" "$2" "$DIR/report" "$DIR/a_test.sh" >/dev/null 2>&1 || true

  local report
  report="$(cat "$DIR/report")"
  assert_contains "no_such_command: " "$report"
  assert_contains "but got" "$report"
  assert_contains "second" "$report"
}

function provide_reports() {
  local mode
  for mode in --no-parallel --parallel; do
    bashunit::data_set "$mode" --report-json
    bashunit::data_set "$mode" --report-junit
    bashunit::data_set "$mode" --report-tap
    bashunit::data_set "$mode" --report-html
    bashunit::data_set "$mode" --report-md
    bashunit::data_set "$mode" --log-gha
  done
}

# The values belong to the failure that the line is about, which is the error.
function test_the_error_stands_first_and_the_failed_assertion_below_it() {
  _file 'function test_both() {' '  assert_same "first" "second"' '  no_such_command' '}'

  _run_json

  local below="✗ Failed: Both\n    Expected 'first'\n    but got  'second'\n    at a_test.sh:2"
  assert_contains " (a_test.sh:3)\n$below\"" "$REPORT"
  assert_contains '"failure_location": { "file": "a_test.sh", "line": 3 }' "$REPORT"
  assert_not_contains '"expected": ' "$REPORT"
}

function test_an_error_on_the_line_of_the_assertion_leaves_the_values() {
  _file 'function test_both() { assert_same "first" "second"; no_such_command; }'

  _run_json

  assert_contains '"line": 1 }, "expected": "first", "actual": "second",' "$REPORT"
}

function test_an_error_in_another_file_leaves_the_line_and_the_values_of_the_assertion() {
  printf '%s\n' 'function fails() {' '  no_such_command' '}' >"$DIR/lib.sh"
  _file "source '$DIR/lib.sh'" 'function test_both() {' '  assert_same "first" "second"' '  fails' '}'

  _run_json

  assert_contains ' (lib.sh:2)\n✗ Failed: Both' "$REPORT"
  assert_contains '"line": 3 }, "expected": "first", "actual": "second",' "$REPORT"
}

function test_a_failed_tear_down_does_not_hide_why_the_test_failed() {
  _file 'function test_in_front() { assert_same "first" "second"; }' 'function tear_down() { no_such_command; }'

  _run_json

  assert_contains '"name": "Tear down"' "$REPORT"
  assert_contains '"message": "no_such_command: ' "$REPORT"
  assert_contains "✗ Failed: In front\n    Expected 'first'" "$REPORT"
}

function test_a_timeout_does_not_hide_a_failed_assertion() {
  _file 'function test_hangs() {' '  assert_same "first" "second"' '  sleep 20' '}'

  _run_json --test-timeout 2

  assert_contains '"message": "Test timed out after 2s' "$REPORT"
  assert_contains "✗ Failed: Hangs\n    Expected 'first'" "$REPORT"
}

function test_what_a_stopped_test_left_open_is_no_failure() {
  _file 'function test_hangs() {' '  bashunit::todo "write it in May"' '  sleep 20' '}'

  _run_json --test-timeout 2

  assert_contains '"message": "Test timed out after 2s' "$REPORT"
  assert_not_contains "in May" "$REPORT"
}

function test_the_number_of_the_iteration_stands_once() {
  _file 'function test_second() {' "  if [ ! -f '$DIR/ran' ]; then : >'$DIR/ran'; assert_same 1 1; return; fi" \
    '  assert_same "first" "second"' '  no_such_command' '}'

  _run_json --repeat 2

  assert_contains "Expected 'first'" "$REPORT"
  assert_same 1 "$(grep -o 'failed on iteration 2 of 2' <<<"$REPORT" | wc -l | tr -d ' ')"
}

# Without the name, the values would seem to belong to the error.
function test_tap_names_the_failure_below_an_error() {
  _file 'function test_both() {' '  assert_same "first" "second"' '  no_such_command' '}'

  REPORT="$(run_bashunit --output tap "$DIR/a_test.sh" 2>/dev/null)" || true

  assert_contains "a_test.sh:3)
    ✗ Failed: Both
        Expected 'first'
        but got  'second'" "$REPORT"
}

# In the same shell, the comparison before leaves its values behind.
function test_a_broken_data_provider_has_no_values_of_the_test_before() {
  _file 'function test_a() { assert_same "first" "second"; }' \
    '# @data_provider no_such_provider' 'function test_b() { assert_same 1 1; }'

  _run_json --no-parallel --run-all

  assert_contains '::test_b"' "$REPORT"
  assert_same 1 "$(grep -c '"expected": ' <<<"$REPORT")"
}

# The next attempt leaves nothing of the first one, which shows how a flaky test fails.
# @data_provider provide_first_failures
function test_a_report_says_why_the_first_attempt_failed() {
  _file 'function test_flaky() {' "  if [ ! -f '$DIR/failed' ]; then" "    : >'$DIR/failed'" "    $1" '  fi' \
    '  assert_same 1 1' '}'

  _run_json --retry 1 "${@:3}"

  assert_contains '"status": "flaky"' "$REPORT"
  assert_contains "\"message\": \"$2" "$REPORT"
}

function provide_first_failures() {
  bashunit::data_set 'no_such_command' 'no_such_command: '
  bashunit::data_set 'return 3' 'The last command of the test failed with exit code 3'
  bashunit::data_set 'sleep 20' 'Test timed out after 2s' --test-timeout 2
  bashunit::data_set 'assert_same 1 2' '✗ Failed: Flaky'
}

function test_a_flaky_test_has_both_reasons_of_the_first_attempt() {
  _file 'function test_flaky() {' "  if [ ! -f '$DIR/failed' ]; then" "    : >'$DIR/failed'" \
    '    assert_same "first" "second"' '    no_such_command' '  fi' '  assert_same 1 1' '}'

  _run_json --retry 1

  assert_contains " (a_test.sh:5)\n✗ Failed: Flaky\n    Expected 'first'" "$REPORT"
}
