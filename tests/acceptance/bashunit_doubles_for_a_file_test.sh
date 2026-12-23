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
  bashunit::data_set "bashunit::mock awk echo doubled"
  bashunit::data_set "bashunit::mock date echo Mon"
  bashunit::data_set "bashunit::mock mkdir false"
  bashunit::data_set "bashunit::mock perl echo doubled"
  bashunit::data_set "bashunit::spy exit"
  bashunit::data_set "bashunit::spy wait"
}

function test_a_double_of_date_does_not_change_the_reports() {
  local dir
  dir="$(bashunit::temp_dir)"
  printf 'function set_up_before_script() { bashunit::mock date echo Mon; }\nfunction test_one() { sleep 0.01; }\n' \
    >"$dir/date_test.sh"

  ./bashunit --skip-env-file --log-junit "$dir/out.xml" --report-json "$dir/out.json" "$dir/date_test.sh" \
    >/dev/null 2>&1

  assert_matches 'timestamp="[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}"' "$(cat "$dir/out.xml")"
  assert_matches '"duration_ms": [1-9]' "$(cat "$dir/out.json")"
}

function test_the_code_under_test_still_gets_the_double() {
  bashunit::mock cd echo "went to"
  bashunit::spy wait

  assert_same "went to /no/such/folder" "$(cd /no/such/folder)"
  wait %1
  assert_have_been_called_with wait "%1"
}

function test_an_exit_trap_of_the_test_gets_the_double() {
  local dir
  dir="$(bashunit::temp_dir)"
  cat >"$dir/trap_test.sh" <<'SH'
function to_log() { echo "double got $1" >"$TRAP_LOG"; }
function test_trap() {
  bashunit::mock cd to_log
  trap 'cd /no/such/folder' EXIT
  assert_same 1 1
}
SH

  TRAP_LOG="$dir/log" ./bashunit --skip-env-file "$dir/trap_test.sh" >/dev/null 2>&1

  assert_same "double got /no/such/folder" "$(cat "$dir/log")"
}

# These assertions print their arguments into another program.
function test_a_double_of_printf_does_not_hide_a_failed_assertion() {
  local dir output
  dir="$(bashunit::temp_dir)"
  cat >"$dir/printf_test.sh" <<'SH'
function set_up() { bashunit::mock printf 0; }
function test_ignore_case() { assert_contains_ignore_case "zzz" "abc"; }
function test_format() { assert_string_not_matches_format "%d" "123"; }
function test_line_count() { assert_line_count 1 $'one\ntwo'; }
SH

  output="$(./bashunit --skip-env-file --no-color "$dir/printf_test.sh" 2>&1)" || true

  assert_contains "3 failed, 3 total" "$(printf '%s' "$output" | tr -s ' ')"
}
