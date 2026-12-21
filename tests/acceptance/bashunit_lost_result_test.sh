#!/usr/bin/env bash
set -euo pipefail

# bashunit writes a test's result when the shell of the test ends. These tests end
# it in a way that used to lose the result, and with it a failed assertion.

function set_up() {
  DIR="$(bashunit::temp_dir)"
  FIXTURE="$DIR/lost_test.sh"
}

# Arguments: $1 - the body of the test, $2 - the body of tear_down,
#            then the options of the run
function _run_body() {
  printf 'function %s() { %s; }\nfunction %s() { %s; }\n' \
    test_lost "$1" tear_down "$2" >"$FIXTURE"
  shift 2
  STATUS=0
  OUTPUT=$(./bashunit --skip-env-file --no-color "$@" "$FIXTURE" 2>&1) || STATUS=$?
  TOTALS=$(printf '%s\n' "$OUTPUT" | grep '^Tests:' | tr -s ' ')
}

function provide_runs() {
  bashunit::data_set --no-parallel
  bashunit::data_set --parallel
  bashunit::data_set --no-parallel --test-timeout 30
}

# @data_provider provide_runs
function test_a_failed_assertion_counts_when_the_test_sets_an_exit_trap() {
  _run_body "trap 'echo from the trap; : >$DIR/trapped' EXIT; assert_same expected actual" \
    ": >$DIR/torn_down" "$@"

  assert_same "1 Tests: 1 failed, 1 total" "$STATUS ${TOTALS/0 passed, /}"
  assert_contains "Expected 'expected'" "$OUTPUT"
  assert_file_exists "$DIR/trapped"
  assert_file_exists "$DIR/torn_down"
}

# @data_provider provide_runs
function test_a_test_that_sets_an_exit_trap_can_pass() {
  _run_body "trap 'echo from the trap; : >$DIR/trapped' EXIT; assert_same 1 1" \
    "echo x >>$DIR/torn_down" "$@"

  assert_same "0 Tests: 1 passed, 1 total" "$STATUS $TOTALS"
  assert_file_exists "$DIR/trapped"
  assert_same x "$(cat "$DIR/torn_down")"
}

# @data_provider provide_runs
function test_a_failed_assertion_counts_when_the_shell_is_replaced_or_exits() {
  local body
  for body in "assert_same expected actual; exec true" \
    "trap 'echo bye' EXIT; assert_same expected actual; exit 0"; do
    _run_body "$body" : "$@"

    assert_same "1 Tests: 1 failed, 1 total" "$STATUS ${TOTALS/0 passed, /}"
    assert_contains "Expected 'expected'" "$OUTPUT"
  done
}

# Nobody can tell how these ended, so they warn and do not fail.
# @data_provider provide_runs
function test_a_lost_result_without_a_failed_assertion_is_risky() {
  local body
  for body in "assert_same 1 1; exec echo replaced" "trap 'echo bye' EXIT; assert_same 1 1; exit 0"; do
    _run_body "$body" : "$@"

    assert_same "0 Tests: 1 risky, 1 total" "$STATUS ${TOTALS/0 passed, /}"
  done
}

# @data_provider provide_runs
function test_an_exit_in_tear_down_keeps_the_result() {
  _run_body "assert_same expected actual" "exit 0" "$@"
  assert_same "1 Tests: 1 failed, 1 total" "$STATUS ${TOTALS/0 passed, /}"
  assert_contains "Expected 'expected'" "$OUTPUT"

  _run_body "assert_same 1 1" "exit 0" "$@"
  assert_same "0 Tests: 1 passed, 1 total" "$STATUS $TOTALS"

  _run_body "assert_same 1 1" "exit 3" "$@"
  assert_same "1 Tests: 1 failed, 1 total" "$STATUS ${TOTALS/0 passed, /}"
  assert_contains "Hook 'tear_down' called exit with status 3" "$OUTPUT"
}

# @data_provider provide_runs
function test_an_exit_trap_set_in_set_up_keeps_the_result() {
  printf 'function %s() { trap "echo bye" EXIT; }\n' set_up >"$DIR/trap.sh"
  printf 'source "%s/trap.sh"\nfunction %s() { bashunit::skip_if true; }\nfunction %s() { assert_same 1 2; }\n' \
    "$DIR" test_skipped test_failing >"$FIXTURE"

  STATUS=0
  OUTPUT=$(./bashunit --skip-env-file --no-color "$@" "$FIXTURE" 2>&1) || STATUS=$?

  assert_same 1 "$STATUS"
  assert_contains "1 skipped, 1 failed, 2 total" "$(printf '%s' "$OUTPUT" | tr -s ' ')"
}

# @data_provider provide_runs
function test_a_set_up_that_sets_an_exit_trap_and_fails_is_reported() {
  printf 'function %s() { trap "echo bye" EXIT; false; }\nfunction %s() { assert_same 1 1; }\n' \
    set_up test_never_runs >"$FIXTURE"

  STATUS=0
  OUTPUT=$(./bashunit --skip-env-file --no-color "$@" "$FIXTURE" 2>&1) || STATUS=$?

  assert_same 1 "$STATUS"
  assert_contains "Error: Set up" "$OUTPUT"
}
