#!/usr/bin/env bash

function _location_helper_for_test() {
  bashunit::console_results::test_location_to_slot
}

function test_print_successful_test_output_no_args() {
  original_simple_output=$BASHUNIT_SIMPLE_OUTPUT
  export BASHUNIT_SIMPLE_OUTPUT=false
  export TERMINAL_WIDTH=120

  local test_name="a custom test"

  assert_matches \
    "✓ Passed.*$test_name.*12ms" \
    "$(BASHUNIT_SHOW_EXECUTION_TIME=true bashunit::console_results::print_successful_test "$test_name" "12")"

  export BASHUNIT_SIMPLE_OUTPUT=$original_simple_output
}

function test_print_successful_test_output_with_args() {
  local original_simple_output=$BASHUNIT_SIMPLE_OUTPUT
  export BASHUNIT_SIMPLE_OUTPUT=false
  export TERMINAL_WIDTH=120

  local test_name="a custom test"
  local data="foo"

  assert_matches \
    "✓ Passed.*$test_name \('$data'\).*12ms" \
    "$(BASHUNIT_SHOW_EXECUTION_TIME=true bashunit::console_results::print_successful_test "$test_name" "12" "$data")"

  export BASHUNIT_SIMPLE_OUTPUT=$original_simple_output
}

function test_print_successful_test_output_in_seconds() {
  local original_simple_output=$BASHUNIT_SIMPLE_OUTPUT
  export BASHUNIT_SIMPLE_OUTPUT=false
  export TERMINAL_WIDTH=120

  local test_name="a test taking seconds"

  assert_matches \
    "✓ Passed.*$test_name.*5.12s" \
    "$(BASHUNIT_SHOW_EXECUTION_TIME=true bashunit::console_results::print_successful_test "$test_name" "5123")"

  export BASHUNIT_SIMPLE_OUTPUT=$original_simple_output
}

function test_print_successful_test_output_in_minutes() {
  local original_simple_output=$BASHUNIT_SIMPLE_OUTPUT
  export BASHUNIT_SIMPLE_OUTPUT=false
  export TERMINAL_WIDTH=120

  local test_name="a test taking minutes"

  assert_matches \
    "✓ Passed.*$test_name.*1m 3s" \
    "$(BASHUNIT_SHOW_EXECUTION_TIME=true bashunit::console_results::print_successful_test "$test_name" "63000")"

  export BASHUNIT_SIMPLE_OUTPUT=$original_simple_output
}

function test_print_successful_test_output_in_minutes_exact() {
  local original_simple_output=$BASHUNIT_SIMPLE_OUTPUT
  export BASHUNIT_SIMPLE_OUTPUT=false
  export TERMINAL_WIDTH=120

  local test_name="a test taking exact minutes"

  assert_matches \
    "✓ Passed.*$test_name.*2m 0s" \
    "$(BASHUNIT_SHOW_EXECUTION_TIME=true bashunit::console_results::print_successful_test "$test_name" "120000")"

  export BASHUNIT_SIMPLE_OUTPUT=$original_simple_output
}

# Without the test on the stack (hooks, runtime errors) the footer falls back to
# the resolved definition line.
function test_test_location_falls_back_to_the_resolved_location() {
  local original=${_BASHUNIT_TEST_LOCATION:-}
  local original_fn=${_BASHUNIT_TEST_LOCATION_FN:-}
  export _BASHUNIT_TEST_LOCATION="tests/foo_test.sh:42"
  _BASHUNIT_TEST_LOCATION_FN="test_not_on_the_stack"

  bashunit::console_results::test_location_to_slot

  assert_contains "at tests/foo_test.sh:42" "$_BASHUNIT_CONSOLE_LOCATION_OUT"

  export _BASHUNIT_TEST_LOCATION="$original"
  _BASHUNIT_TEST_LOCATION_FN="$original_fn"
}

# The suffix resolves the location on demand now (#1346), so "unknown" means
# the inputs are gone too -- clearing only the cached value would just make it
# resolve the test that is running.
function test_test_location_empty_when_unset() {
  local original=${_BASHUNIT_TEST_LOCATION:-}
  local original_fn=${_BASHUNIT_TEST_LOCATION_FN:-}
  unset _BASHUNIT_TEST_LOCATION
  unset _BASHUNIT_TEST_LOCATION_FN

  bashunit::console_results::test_location_to_slot

  assert_empty "$_BASHUNIT_CONSOLE_LOCATION_OUT"

  export _BASHUNIT_TEST_LOCATION="$original"
  export _BASHUNIT_TEST_LOCATION_FN="$original_fn"
}

function test_test_location_names_the_test_body_line_and_the_helper() {
  local original_fn=${_BASHUNIT_TEST_LOCATION_FN:-}
  local original_file=${_BASHUNIT_TEST_LOCATION_FILE:-}
  _BASHUNIT_TEST_LOCATION_FN="test_test_location_names_the_test_body_line_and_the_helper"
  # Another spelling of the path of this file
  _BASHUNIT_TEST_LOCATION_FILE="${BASH_SOURCE[0]%/*}/../console/test_line_test.sh"
  local file=$_BASHUNIT_TEST_LOCATION_FILE

  local call_line=$((LINENO + 1))
  _location_helper_for_test
  local out=$_BASHUNIT_CONSOLE_LOCATION_OUT

  _BASHUNIT_TEST_LOCATION_FN="$original_fn"
  _BASHUNIT_TEST_LOCATION_FILE="$original_file"
  assert_contains "at $file:$call_line" "$out"
  assert_contains "in _location_helper_for_test at $file:" "$out"
}

function test_worker_stderr_drops_bash_job_control_noise() {
  local stderr_file out
  stderr_file=$(bashunit::temp_file worker_stderr)
  printf '%s\n' \
    './src/runner/exec.sh: child setpgid (68809 to 68809): Operation not permitted' \
    'diagnostic written by the file under test' >"$stderr_file"

  out=$(bashunit::console_results::print_worker_stderr "some_test.sh" "$stderr_file" 2>&1)

  assert_contains "diagnostic written by the file under test" "$out"
  assert_not_contains "child setpgid" "$out"
}

function test_worker_stderr_block_is_omitted_when_only_job_control_noise() {
  local stderr_file out
  stderr_file=$(bashunit::temp_file worker_stderr)
  printf '%s\n' \
    './src/runner/exec.sh: child setpgid (1 to 1): Operation not permitted' >"$stderr_file"

  out=$(bashunit::console_results::print_worker_stderr "some_test.sh" "$stderr_file" 2>&1)

  assert_empty "$out"
}
