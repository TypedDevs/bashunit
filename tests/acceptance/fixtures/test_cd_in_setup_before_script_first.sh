#!/usr/bin/env bash
set -euo pipefail

# Fixture: the first file changes the directory, and the second one still runs.

function set_up_before_script() {
  cd "$(bashunit::temp_dir)" || return 1
}

function test_first_file_runs() {
  assert_equals "first" "first"
}
