#!/usr/bin/env bash
set -euo pipefail

function test_bashunit_when_a_test_returns_non_zero() {
  local test_file=tests/acceptance/fixtures/test_bashunit_when_a_test_returns_non_zero.sh

  local output exit_code=0
  output="$(run_bashunit --no-parallel "$test_file")" || exit_code=$?
  assert_match_snapshot "$output"
  assert_general_error "" "" "$exit_code"
}
