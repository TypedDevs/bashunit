#!/usr/bin/env bash
set -euo pipefail

# Without a row, a test would disappear from the run. The message has to name the provider.

function run_fixture() { # $1 = file contents
  local fixture
  fixture="$(bashunit::temp_file provider_missing).sh"
  printf '%s\n' "$1" >"$fixture"

  local actual
  set +e
  actual="$(run_bashunit --no-parallel "$fixture" 2>&1)"
  set -e

  printf '%s' "$actual" | strip_ansi
}

function test_an_undefined_data_provider_names_itself() {
  local actual
  actual="$(run_fixture '# @data_provider provider_typo
function test_undefined() { assert_same "a" "$1"; }')"

  assert_contains "provider_typo" "$actual"
  assert_not_contains "No tests found" "$actual"
}

function test_an_undefined_data_provider_still_fails_the_run() {
  local fixture
  fixture="$(bashunit::temp_file provider_missing_code).sh"
  printf '%s\n' '# @data_provider provider_typo
function test_undefined_code() { assert_same "a" "$1"; }' >"$fixture"

  # Under --strict the suite runs with `set -e`, so the non-zero exit under
  # test would abort this function before the assertion ever ran.
  local code=0
  run_bashunit --no-parallel "$fixture" >/dev/null 2>&1 || code=$?

  # The code goes in $3: assert_general_error reads ${3-"$?"}, and after the
  # `|| code=$?` above `$?` is the assignment's own zero.
  assert_general_error "" "" "$code"
}

function test_a_data_provider_that_yields_no_data_says_so() {
  local actual
  actual="$(run_fixture 'function provider_empty() { :; }
# @data_provider provider_empty
function test_empty() { assert_same "a" "$1"; }')"

  assert_contains "provider_empty" "$actual"
  assert_not_contains "No tests found" "$actual"
}

# A worker's counters are lost when it ends, so the failure needs a .result file.
function test_the_failure_survives_parallel_aggregation() {
  local fixture
  fixture="$(bashunit::temp_file provider_missing_parallel).sh"
  printf '%s\n' 'function test_ok() { assert_same 1 1; }
# @data_provider nope
function test_broken() { assert_same "a" "$1"; }' >"$fixture"

  local actual
  set +e
  actual="$(run_bashunit --parallel "$fixture" 2>&1)"
  local code=$?
  set -e

  assert_same 1 "$code"
  assert_contains "1 failed" "$(printf '%s' "$actual" | strip_ansi)"
}

function test_a_working_data_provider_is_unaffected() {
  local actual
  actual="$(run_fixture 'function provider_ok() { echo "a"; echo "a"; }
# @data_provider provider_ok
function test_ok_data() { assert_same "a" "$1"; }')"

  assert_contains "2 passed" "$actual"
  assert_not_contains "data provider" "$actual"
}
