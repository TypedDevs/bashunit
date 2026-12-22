#!/usr/bin/env bash
set -euo pipefail

# A double from set_up_before_script lives in the shell that runs the tests, so the
# code of bashunit must not call it.

# @data_provider provide_doubles
function test_a_double_for_the_whole_file_does_not_change_the_results() {
  local dir mode output status
  dir="$(bashunit::temp_dir)"
  cat >"$dir/doubled_test.sh" <<SH
function set_up_before_script() { $1; }
function tear_down() { echo "from tear_down"; }
function test_passing() { assert_same 1 1; }
function test_failing() { assert_same 1 2; }
function test_failing_too() { assert_same 1 2; }
SH

  for mode in --no-parallel --parallel; do
    status=0
    output="$(./bashunit --skip-env-file --no-color "$mode" "$dir/doubled_test.sh" 2>&1)" || status=$?

    assert_contains "1 passed, 2 failed, 3 total" "$(printf '%s' "$output" | tr -s ' ')"
    assert_same "$mode: 1" "$mode: $status"
  done
}

function provide_doubles() {
  bashunit::data_set "bashunit::mock : 1"
  bashunit::data_set "bashunit::mock cd 1"
  bashunit::data_set "bashunit::mock exit 0"
  bashunit::data_set "bashunit::mock export 1"
  bashunit::data_set "bashunit::mock printf 0"
  bashunit::data_set "bashunit::mock true 1"
  bashunit::data_set "bashunit::mock wait 0"
  bashunit::data_set "bashunit::spy exit"
  bashunit::data_set "bashunit::spy wait"
}

function test_the_code_under_test_still_gets_the_double() {
  bashunit::mock cd echo "went to"
  bashunit::spy wait

  assert_same "went to /no/such/folder" "$(cd /no/such/folder)"
  wait %1
  assert_have_been_called_with wait "%1"
}
