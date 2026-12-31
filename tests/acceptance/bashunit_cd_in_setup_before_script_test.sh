#!/usr/bin/env bash
set -euo pipefail

function test_subsequent_tests_run_when_set_up_before_script_changes_directory() {
  local first_file=./tests/acceptance/fixtures/test_cd_in_setup_before_script_first.sh
  local second_file=./tests/acceptance/fixtures/test_cd_in_setup_before_script_second.sh

  local actual_raw
  actual_raw="$(run_bashunit --no-parallel "$first_file" "$second_file")"

  local actual
  actual="$(printf "%s" "$actual_raw" | strip_ansi)"

  assert_contains "Running" "$actual"
  assert_contains "test_cd_in_setup_before_script_first.sh" "$actual"
  assert_contains "test_cd_in_setup_before_script_second.sh" "$actual"

  assert_contains "2 passed, 2 total" "$actual"
  assert_successful_code "$(run_bashunit --no-parallel "$first_file" "$second_file")"
}
