#!/usr/bin/env bash
set -euo pipefail

function test_second_file_runs() {
  assert_equals "second" "second"
}
