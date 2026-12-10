#!/usr/bin/env bash
set -euo pipefail

function test_bashunit_resets_custom_title_between_tests() {
  local test_file=./tests/acceptance/fixtures/test_custom_title.sh
  local output
  output="$(run_bashunit --no-parallel "$test_file")"
  assert_successful_code "$output"
  assert_contains "🔥 handles invalid input with 💣" "$output"
  assert_contains "Default title" "$output"
}
