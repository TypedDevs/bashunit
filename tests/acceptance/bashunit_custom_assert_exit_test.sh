#!/usr/bin/env bash
set -euo pipefail

# bashunit::assert_that returns 1 on a failure. When it is the last command of a test, the
# test returns 1 as well. That is a failure, and not an error on top of it.

function set_up_before_script() {
  FIXTURES="./tests/acceptance/fixtures/custom_assert_trailing"
}

function _run_trailing_fixture() {
  ./bashunit --no-parallel --no-color \
    --boot "$FIXTURES/bootstrap.sh" "$FIXTURES/trailing.sh" 2>&1 || true
}

function test_a_trailing_custom_assertion_reports_one_failure() {
  local output
  output="$(_run_trailing_fixture)"

  assert_contains "✗ Failed: Value is not positive" "$output"
  assert_contains "Tests:      1 failed, 1 total" "$output"
}

function test_a_trailing_custom_assertion_reports_no_execution_error() {
  local output
  output="$(_run_trailing_fixture)"

  assert_not_contains "✗ Error" "$output"
}

# A real error still counts, also after a failed assertion.
function test_a_runtime_error_after_a_failed_assertion_is_still_an_error() {
  local dir output
  dir="$(bashunit::temp_dir)"
  printf 'function test_broken() {\n  assert_same "a" "b"\n  no_such_command_at_all\n}\n' \
    >"$dir/broken.sh"

  output="$(./bashunit --no-parallel --no-color "$dir/broken.sh" 2>&1 || true)"

  assert_contains "✗ Error" "$output"
  assert_contains "no_such_command_at_all: " "$output"
}
