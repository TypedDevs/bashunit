#!/usr/bin/env bash
set -euo pipefail

# The docs send new users to `example/`, and no other test runs it. This one looks only at
# the result, so that a new example does not break it.

function set_up_before_script() {
  ROOT_DIR="$(pwd)"
}

function _run_example() { # $@ = extra flags
  (cd "$ROOT_DIR" && ./bashunit "$@" example 2>&1) || echo "EXIT_FAILURE"
}

# The command the README documents, verbatim -- no trailing slash.
function test_the_documented_example_command_succeeds() {
  local output
  output="$(_run_example --no-parallel | strip_ansi)"

  assert_not_contains "EXIT_FAILURE" "$output"
  assert_contains "All tests passed" "$output"
}

function test_the_example_folder_passes_in_parallel_too() {
  local output
  output="$(_run_example --parallel | strip_ansi)"

  assert_not_contains "EXIT_FAILURE" "$output"
  assert_contains "All tests passed" "$output"
}

# Without tests in the folder, the others would pass and check nothing.
function test_the_example_folder_actually_holds_tests() {
  local output
  output="$(_run_example --no-parallel --list)"

  assert_not_contains "EXIT_FAILURE" "$output"
  assert_matches "[1-9][0-9]* tests" "$output"
}
