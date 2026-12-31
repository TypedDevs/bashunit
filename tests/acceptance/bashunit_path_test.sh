#!/usr/bin/env bash
set -euo pipefail

function set_up_before_script() {
  TEST_ENV_FILE_WITH_PATH="tests/acceptance/fixtures/.env.with_path"
}

function test_bashunit_without_path_env_nor_argument() {
  local output exit_code=0
  output="$(run_bashunit --no-parallel)" || exit_code=$?
  assert_match_snapshot "$output"
  assert_general_error "" "" "$exit_code"
}

function test_bashunit_with_argument_path() {
  local path="tests/acceptance/fixtures/tests_path"

  local output exit_code=0
  output="$(run_bashunit --no-parallel "$path")" || exit_code=$?
  assert_match_snapshot "$output"
  assert_successful_code "" "" "$exit_code"
}

function test_bashunit_with_env_default_path() {
  local output exit_code=0
  output="$(./bashunit --no-parallel --env "$TEST_ENV_FILE_WITH_PATH")" || exit_code=$?
  assert_match_snapshot "$output"
  assert_successful_code "" "" "$exit_code"
}

# With 2>&1, because the message about a wrong path goes to stderr.
function test_bashunit_argument_overloads_default_path() {
  local path="tests/acceptance/fixtures/wrong_path"

  local output exit_code=0
  output="$(./bashunit --no-parallel "$path" --env "$TEST_ENV_FILE_WITH_PATH" 2>&1)" || exit_code=$?
  assert_match_snapshot "$output"
  assert_general_error "" "" "$exit_code"
}

# An empty folder is not the same as no argument. The default folder must not run instead of it.
function test_an_argument_selecting_nothing_does_not_fall_back_to_the_default_path() {
  local empty_dir
  empty_dir="$(bashunit::temp_dir)"

  local ec=0
  local output
  output=$(./bashunit --no-parallel "$empty_dir" --env "$TEST_ENV_FILE_WITH_PATH" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "No tests found" "$output"
  assert_not_contains "Assert greater and less than" "$output"
}
