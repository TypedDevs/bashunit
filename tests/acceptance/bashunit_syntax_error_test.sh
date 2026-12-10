#!/usr/bin/env bash
set -euo pipefail

function test_bashunit_when_test_file_has_syntax_error() {
  local test_file=./tests/acceptance/fixtures/test_bashunit_when_syntax_error.bash

  local actual_raw
  set +e
  actual_raw="$(run_bashunit \
    --no-parallel --detailed "$test_file" 2>&1)"
  set -e

  local actual
  actual="$(printf "%s" "$actual_raw" | strip_ansi)"

  assert_contains "failed" "$actual"
  assert_contains "Error" "$actual"
  assert_general_error "$(run_bashunit \
    --no-parallel "$test_file" 2>&1)"
}
