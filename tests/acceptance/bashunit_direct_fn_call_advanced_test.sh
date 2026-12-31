#!/usr/bin/env bash
set -euo pipefail

function set_up() {
  export BASHUNIT_SIMPLE_OUTPUT=false
}

function test_bashunit_direct_fn_call_failure() {
  local expected="foo"
  local actual="bar"

  assert_match_snapshot \
    "$(./bashunit assert --env "$TEST_ENV_FILE" assert_same "$expected" $actual 2>&1)"
  assert_general_error \
    "$(./bashunit assert --env "$TEST_ENV_FILE" assert_same "$expected" $actual)"
}

function test_bashunit_direct_fn_call_non_existing_fn() {
  assert_match_snapshot "$(./bashunit assert --env "$TEST_ENV_FILE" non_existing_fn 2>&1)"
  assert_command_not_found "$(./bashunit assert --env "$TEST_ENV_FILE" non_existing_fn)"
}

# shellcheck disable=SC2155
function test_bashunit_assert_exit_code_successful_with_inner_func() {
  local temp=$(mktemp)
  # shellcheck disable=SC2116
  local output="$(./bashunit assert exit_code "0" "$(echo "unknown command")" 2>"$temp")"

  assert_empty "$output"
  assert_file_contains "$temp" "Command not found: unknown command"
}

# shellcheck disable=SC2155
function test_bashunit_assert_exit_code_error_with_inner_func() {
  local temp=$(mktemp)
  # shellcheck disable=SC2116
  local output="$(NO_COLOR=1 ./bashunit assert exit_code "1" "$(echo "unknown command")" 2>"$temp")"

  assert_empty "$output"
  assert_same "Command not found: unknown command
✗ Failed: assert exit_code
    Expected '0'
    to be '1'" "$(cat "$temp")"
}

function test_bashunit_assert_exit_code_str_successful_code() {
  ./bashunit assert exit_code "0" "./bashunit assert same 1 1"
  assert_successful_code
}

function test_bashunit_assert_exit_code_str_general_error() {
  ./bashunit assert exit_code "1" "./bashunit assert same 1 2"
  assert_successful_code
}

# shellcheck disable=SC2155
function test_bashunit_assert_exit_code_str_successful_but_exit_code_error() {
  local temp=$(mktemp)
  local output="$(NO_COLOR=1 ./bashunit assert exit_code "1" "echo something to stdout" 2>"$temp")"

  assert_same "something to stdout" "$output"
  assert_same "✗ Failed: assert exit_code
    Expected '1'
    but got  '0'" "$(cat "$temp")"
}

# shellcheck disable=SC2155
function test_bashunit_assert_exit_code_str_successful_and_exit_code_ok() {
  local temp=$(mktemp)
  local output="$(./bashunit assert exit_code "0" "echo something to stdout" 2>"$temp")"

  assert_same "something to stdout" "$output"
  assert_empty "$(cat "$temp")"
}
