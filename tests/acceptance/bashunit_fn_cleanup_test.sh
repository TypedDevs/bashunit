#!/usr/bin/env bash
set -euo pipefail

# A test runs in a subshell, which is a copy of the main shell. If the functions of all files
# stayed there, each file would make the next one slower.

function test_test_functions_are_unset_after_their_file_ran() {
  local first_file=./tests/acceptance/fixtures/test_fn_cleanup_first.sh
  local second_file=./tests/acceptance/fixtures/test_fn_cleanup_second.sh

  local actual
  actual="$(run_bashunit --no-parallel "$first_file" "$second_file" | strip_ansi)"

  assert_contains "2 passed, 2 total" "$actual"
}

function test_test_functions_are_unset_after_their_file_ran_in_parallel() {
  local first_file=./tests/acceptance/fixtures/test_fn_cleanup_first.sh
  local second_file=./tests/acceptance/fixtures/test_fn_cleanup_second.sh

  local actual
  actual="$(run_bashunit --parallel "$first_file" "$second_file" | strip_ansi)"

  assert_contains "2 passed, 2 total" "$actual"
}
