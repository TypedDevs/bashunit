#!/usr/bin/env bash
set -euo pipefail

function test_previous_file_test_functions_are_unset() {
  local defined="no"
  if declare -F test_fn_cleanup_marker_from_first_file >/dev/null 2>&1; then
    defined="yes"
  fi
  assert_equals "no" "$defined"
}
