#!/usr/bin/env bash
# shellcheck disable=SC2016 # fixture lines are written literally, not expanded
set -euo pipefail

# The "at <file>:<line>" footer names the line in the test body that led to the
# failure, not the line that defines the test. An assertion inside a helper adds
# "in <helper> at <file>:<line>". The "N) file:line" header keeps the definition
# line, which reports and editors already depend on.

function _write_location_fixture() {
  local file=$1
  shift
  printf '%s\n' "$@" >"$file"
}

function test_failure_location_names_the_helper_call_line() {
  local dir file output
  dir="$(bashunit::temp_dir)"
  file="$dir/helper.sh"
  _write_location_fixture "$file" \
    'function helper() { assert_equals 1 2; }' \
    'function test_through_helper() {' \
    '  helper' \
    '}'

  output="$(./bashunit --skip-env-file --no-parallel --no-color "$file" 2>&1 || true)"

  assert_contains "    at $file:3" "$output"
  assert_contains "    in helper at $file:1" "$output"
  assert_not_contains "at $file:2" "$output"
}

function test_failure_location_is_the_same_under_parallel() {
  local dir file output
  dir="$(bashunit::temp_dir)"
  file="$dir/helper_parallel.sh"
  _write_location_fixture "$file" \
    'function helper_parallel() { assert_equals 1 2; }' \
    'function test_through_helper_in_parallel() {' \
    '  helper_parallel' \
    '}'

  output="$(./bashunit --skip-env-file --parallel --no-color "$file" 2>&1 || true)"

  assert_contains "    at $file:3" "$output"
  assert_contains "    in helper_parallel at $file:1" "$output"
}

function test_failure_location_names_a_direct_assertion_line() {
  local dir file output
  dir="$(bashunit::temp_dir)"
  file="$dir/direct.sh"
  _write_location_fixture "$file" \
    '#!/usr/bin/env bash' \
    'function test_direct_assertion() {' \
    '  local value=2' \
    '  assert_equals 1 "$value"' \
    '}'

  output="$(./bashunit --skip-env-file --no-parallel --no-color "$file" 2>&1 || true)"

  assert_contains "    at $file:4" "$output"
  assert_not_contains "    in " "$output"
}

function test_failure_location_header_keeps_the_definition_line() {
  local dir file output
  dir="$(bashunit::temp_dir)"
  file="$dir/header.sh"
  _write_location_fixture "$file" \
    'function test_header_definition() {' \
    '  assert_equals 1 2' \
    '}'

  output="$(./bashunit --skip-env-file --no-parallel --no-color "$file" 2>&1 || true)"

  assert_contains "1) $file:1" "$output"
  assert_contains "    at $file:2" "$output"
}

function test_failure_location_treats_a_custom_assertion_as_the_assertion() {
  local dir file output
  dir="$(bashunit::temp_dir)"
  file="$dir/custom.sh"
  _write_location_fixture "$file" \
    'function assert_positive() {' \
    '  bashunit::assertion_failed "positive" "$1"' \
    '}' \
    'function test_custom_assertion() {' \
    '  assert_positive -1' \
    '}'

  output="$(./bashunit --skip-env-file --no-parallel --no-color "$file" 2>&1 || true)"

  assert_contains "    at $file:5" "$output"
  assert_not_contains "    in " "$output"
}

function test_failure_location_names_a_helper_that_calls_bashunit_fail() {
  local dir file output
  dir="$(bashunit::temp_dir)"
  file="$dir/fail.sh"
  _write_location_fixture "$file" \
    'function check_ready() {' \
    '  bashunit::fail "not ready"' \
    '}' \
    'function test_fail_through_helper() {' \
    '  check_ready' \
    '}'

  output="$(./bashunit --skip-env-file --no-parallel --no-color "$file" 2>&1 || true)"

  assert_contains "    at $file:5" "$output"
  assert_contains "    in check_ready at $file:2" "$output"
}

function test_failure_location_names_the_line_of_a_runtime_error() {
  local dir file output
  dir="$(bashunit::temp_dir)"
  file="$dir/runtime.sh"
  _write_location_fixture "$file" \
    'function test_runtime_error() {' \
    '  no_such_command_for_location' \
    '}'

  output="$(./bashunit --skip-env-file --no-parallel --no-color "$file" 2>&1 || true)"

  assert_contains "✗ Error" "$output"
  assert_contains "    at $file:2" "$output"
  assert_contains "1) $file:1" "$output"
}

function test_failure_location_of_assert_once_names_the_failing_call_not_the_flush() {
  local dir file output
  dir="$(bashunit::temp_dir)"
  file="$dir/once.sh"
  _write_location_fixture "$file" \
    'function assert_user() { bashunit::assert_once; assert_equals 1 "$1"; }' \
    'function test_once_custom_assertion() {' \
    '  assert_user 2' \
    '  assert_equals 1 1' \
    '}'

  output="$(./bashunit --skip-env-file --no-parallel --no-color "$file" 2>&1 || true)"

  assert_contains "    at $file:3" "$output"
  assert_not_contains "at $file:4" "$output"
}

function test_failure_location_of_assert_once_in_a_loop_names_the_failing_iteration() {
  local dir file output
  dir="$(bashunit::temp_dir)"
  file="$dir/once_loop.sh"
  _write_location_fixture "$file" \
    'function check_user() {' \
    '  bashunit::assert_once' \
    '  assert_equals 1 "$1"' \
    '}' \
    'function test_once_helper_loop() {' \
    '  local i' \
    '  for i in 1 2 1; do check_user "$i"; done' \
    '}'

  output="$(./bashunit --skip-env-file --no-parallel --no-color "$file" 2>&1 || true)"

  assert_contains "    at $file:7" "$output"
  assert_contains "    in check_user at $file:3" "$output"
  assert_not_contains "in check_user at $file:2" "$output"
}

function test_failure_location_of_assert_once_survives_an_assertion_capture() {
  local dir file output
  dir="$(bashunit::temp_dir)"
  file="$dir/once_capture.sh"
  _write_location_fixture "$file" \
    'function check_location_capture() {' \
    '  bashunit::assert_once' \
    '  assert_equals 1 2' \
    '  assert_assertion_fails assert_equals 1 2' \
    '}' \
    'function test_once_location_capture() {' \
    '  check_location_capture' \
    '  assert_equals 1 1' \
    '}'

  output="$(./bashunit --skip-env-file --no-parallel --no-color "$file" 2>&1 || true)"

  assert_contains "    at $file:7" "$output"
  assert_contains "    in check_location_capture at $file:3" "$output"
  assert_not_contains "at $file:8" "$output"
}

function test_failure_summary_quotes_the_rerun_command() {
  local dir file output command replay status=0
  dir="$(bashunit::temp_dir)"
  file="$dir/owner's login.sh"
  _write_location_fixture "$file" \
    'test_quoted_rerun() { assert_same "C:\code" "D:\work"; }' \
    'test_quoted_rerun_longer() { assert_same ok ok; }'
  output="$(./bashunit --skip-env-file --no-parallel --no-color "$file" || true)"
  command="$(printf '%q test --id %q' ./bashunit "$file::test_quoted_rerun")"
  assert_contains "|    Expected 'C:\code'" "$output"
  assert_contains 'assert_same "C:\code" "D:\work"' "$output"
  assert_contains "Rerun: $command" "$output"
  command="${output#*Rerun: }"
  command="${command%%$'\n'*}"
  replay="$(BASHUNIT_NO_COLOR=true bash -c "$command")" || status=$?
  assert_same 1 "$status"
  assert_contains '1 failed, 1 total' "$replay"
}

function test_file_hook_failure_has_no_rerun_command() {
  local dir file output
  dir="$(bashunit::temp_dir)"
  file="$dir/setup.sh"
  _write_location_fixture "$file" \
    'set_up_before_script() { return 1; }' \
    'test_after_failed_setup() { assert_same ok ok; }'
  output="$(./bashunit --skip-env-file --no-parallel --no-color "$file" 2>&1 || true)"
  assert_contains 'set_up_before_script' "$output"
  assert_not_contains 'Rerun:' "$output"
}

function provide_run_modes() {
  bashunit::data_set --no-parallel
  bashunit::data_set --parallel
}

# @data_provider provide_run_modes
function test_failure_location_in_set_up_and_tear_down_names_the_test_and_the_line() {
  local dir file output
  dir="$(bashunit::temp_dir)"
  file="$dir/hooks_of_a_test.sh"
  _write_location_fixture "$file" \
    'function check_state() { assert_same "clean" "$1"; }' \
    'function set_up() {' \
    '  assert_same "ready" "asleep"' \
    '}' \
    'function tear_down() {' \
    '  check_state "dirty"' \
    '  bashunit::fail "still dirty"' \
    '}' \
    'function test_between_two_hooks() { assert_same 1 1; }'

  output="$(./bashunit --skip-env-file "$1" --run-all --no-color --detailed "$file" 2>&1 || true)"

  assert_contains "✗ Failed: Between two hooks
    Expected 'ready'
    but got  'asleep'
    at $file:3
✗ Failed: Between two hooks
    Expected 'clean'
    but got  'dirty'
    at $file:6
    in check_state at $file:1
✗ Failed: Between two hooks
    Message: 'still dirty'
    at $file:7" "$output"
  # The summary keeps the definition line, behind "1)" or "*)".
  assert_contains ") $file:9" "$output"
}

function test_failure_location_of_a_hook_from_another_file_names_that_file() {
  local dir output
  dir="$(bashunit::temp_dir)"
  _write_location_fixture "$dir/common.sh" '' 'function set_up() { assert_same 1 2; }'
  _write_location_fixture "$dir/a.sh" 'source "${BASH_SOURCE[0]%/*}/common.sh"' 'function test_x() { assert_same 1 1; }'

  output="$(./bashunit --skip-env-file --no-parallel --no-color --output json "$dir/a.sh" 2>&1 || true)"

  assert_contains "✗ Failed: X\n    Expected '1'\n    but got  '2'\n    at $dir/common.sh:2\"" "$output"
  assert_contains '"failure_location": null' "$output"
}

function test_failure_location_when_the_test_calls_its_set_up_itself() {
  local dir file output
  dir="$(bashunit::temp_dir)"
  file="$dir/calls_set_up.sh"
  _write_location_fixture "$file" \
    'function set_up() {' \
    '  assert_same "$COUNT" ""' \
    '}' \
    'function test_set_up_again() {' \
    '  COUNT=1' \
    '  set_up' \
    '}'

  output="$(./bashunit --skip-env-file --no-parallel --no-color "$file" 2>&1 || true)"

  assert_contains "    at $file:6
    in set_up at $file:2" "$output"
}

# The place was the one of the last test in the file before.
# @data_provider provide_run_modes
function test_failure_location_in_the_hooks_of_a_file_and_outside_of_functions() {
  local dir output
  dir="$(bashunit::temp_dir)"
  _write_location_fixture "$dir/a.sh" \
    'function test_a() { assert_same 1 1; }' \
    'function tear_down_after_script() {' \
    '  assert_same "stopped" "running"' \
    '}'
  _write_location_fixture "$dir/b.sh" '' '' '' '' \
    'function set_up_before_script() {' \
    '  local state="off"' \
    '  assert_same "on" "$state"' \
    '}' \
    'function test_b() { assert_same 1 1; }'
  _write_location_fixture "$dir/c.sh" '' '' 'assert_same "x" "y"' 'function test_c() { assert_same 1 1; }'

  output="$(./bashunit --skip-env-file "$1" --no-color --detailed --report-json "$dir/report.json" \
    "$dir/a.sh" "$dir/b.sh" "$dir/c.sh" 2>&1 || true)"

  assert_contains "        but got  'running'
        at $dir/a.sh:3
    at $dir/a.sh:2" "$output"
  assert_contains "        but got  'off'
        at $dir/b.sh:7
    at $dir/b.sh:5" "$output"
  assert_contains "        but got  'y'
        at $dir/c.sh:3
    at $dir/c.sh" "$output"
  assert_contains "\"failure_location\": { \"file\": \"$dir/a.sh\", \"line\": 3 }" "$(cat "$dir/report.json")"
  assert_contains "\"failure_location\": { \"file\": \"$dir/b.sh\", \"line\": 7 }" "$(cat "$dir/report.json")"
  assert_contains "\"failure_location\": { \"file\": \"$dir/c.sh\", \"line\": 3 }" "$(cat "$dir/report.json")"
}
