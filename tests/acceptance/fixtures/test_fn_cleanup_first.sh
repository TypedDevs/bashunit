#!/usr/bin/env bash
set -euo pipefail

# Fixture: the functions of this file must be gone when the second file runs.

function test_fn_cleanup_marker_from_first_file() {
  assert_equals "first" "first"
}
