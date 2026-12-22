#!/usr/bin/env bash
set -euo pipefail

function test_tap_output_passing_tests_matches_snapshot() {
  local test_file=tests/acceptance/fixtures/test_bashunit_when_a_test_passes.sh

  assert_match_snapshot "$(run_bashunit --no-parallel --output tap "$test_file")"
}

function test_tap_output_failing_tests_matches_snapshot() {
  local test_file=tests/acceptance/fixtures/test_bashunit_when_a_test_fail.sh

  assert_match_snapshot "$(run_bashunit --no-parallel --output tap "$test_file" 2>&1 || true)"
}

function test_tap_output_env_var_equivalent_to_flag() {
  local test_file=tests/acceptance/fixtures/test_bashunit_when_a_test_passes.sh
  local via_flag
  local via_env

  via_flag=$(run_bashunit --no-parallel --output tap "$test_file")
  via_env=$(BASHUNIT_OUTPUT_FORMAT=tap run_bashunit --no-parallel "$test_file")

  assert_equals "$via_flag" "$via_env"
}

function test_tap_output_exits_non_zero_on_failure() {
  local test_file=tests/acceptance/fixtures/test_bashunit_when_a_test_fail.sh

  assert_general_error "$(run_bashunit --no-parallel --output tap "$test_file" 2>&1)"
}

# TAP 13 reads an unescaped `#` on a test line as the start of a directive, so a
# title holding one hands the consumer a directive bashunit never meant. The
# dangerous direction is a FAILING test titled "... # SKIP ...": every consumer
# reads `not ok` with a SKIP directive as not-a-failure, and the failure leaves
# CI silently.
#
# `--report-tap` has escaped this since #1119; the `--output tap` stream, which
# a different emitter writes, never did.
function test_output_tap_escapes_a_hash_in_the_description() {
  local dir
  dir="$(bashunit::temp_dir tap_hash)"
  {
    printf 'function test_titled() {\n'
    printf '  bashunit::set_test_title "validates input # SKIP unsupported"\n'
    printf '  assert_same "expected" "actual"\n'
    printf '}\n'
  } >"$dir/hash_test.sh"

  local output
  output=$(run_bashunit --no-parallel --no-color \
    --output tap "$dir/hash_test.sh" 2>/dev/null) || true

  local line
  line=$(printf '%s\n' "$output" | grep -E '^not ok' | head -1)

  assert_contains '\#' "$line"
  assert_not_contains ' # SKIP' "$line"
}

function test_output_tap_keeps_a_number_at_the_end_of_a_name() {
  local dir output
  dir="$(bashunit::temp_dir)"
  printf '%s\n' 'function test_http_404() { assert_same 1 1; }' 'function test_case_2() { :; }' \
    'function test_later_3() { bashunit::skip "until    version 5"; }' 'function test_red_4() { assert_same 1 2; }' \
    'function test_plan_5() { bashunit::todo "in    May"; }' \
    >"$dir/number_test.sh"

  output="$(BASHUNIT_SHOW_EXECUTION_TIME=true ./bashunit --skip-env-file --output tap \
    "$dir/number_test.sh" 2>&1)" || true

  assert_contains $'\nok 1 - Http 404\n' "$output"
  assert_contains $'\nok 2 - Case 2 # RISKY no assertions\n' "$output"
  assert_contains $'\nok 3 - Later 3 # SKIP until    version 5\n' "$output"
  assert_contains $'\nnot ok 4 - Red 4\n' "$output"
  assert_contains $'\nok 5 - Plan 5 # TODO in    May\n' "$output"
}

# The workers numbered their tests from 1, the plan was "1..0", and the lines of two
# failures mixed.
function test_output_tap_of_a_parallel_run_is_one_valid_report() {
  local dir output status=0
  dir="$(bashunit::temp_dir)"
  printf '%s\n' 'function test_green() { assert_same 1 1; }' 'function test_red_one() { assert_same 1 2; }' \
    'function test_left_out() { bashunit::skip "needs jq"; }' >"$dir/first_test.sh"
  printf '%s\n' 'function test_red_two() { assert_same 3 4; }' 'function test_planned() { bashunit::todo "in May"; }' \
    'function tear_down_after_script() { false; }' >"$dir/second_test.sh"

  output="$(run_bashunit --parallel --jobs 4 --output tap "$dir" 2>/dev/null)" || status=$?

  assert_same 1 "$status"
  assert_same $'TAP version 13\n1..6' "$(printf '%s\n' "$output" | head -2)"
  assert_same "1 2 3 4 5 6 " \
    "$(printf '%s\n' "$output" | sed -n -e 's/^ok \([0-9]*\) .*/\1/p' -e 's/^not ok \([0-9]*\) .*/\1/p' | tr '\n' ' ')"
  assert_matches "ok [0-9] - Green" "$output"
  assert_matches "not ok [0-9] - Red one" "$output"
  assert_matches "ok [0-9] - Left out # SKIP needs jq" "$output"
  assert_matches "ok [0-9] - Planned # TODO in May" "$output"
  assert_matches "not ok [0-9] - Tear down after script" "$output"
}

# @data_provider provide_formats
function test_the_exit_code_is_the_same_in_every_format() {
  local dir mode
  dir="$(bashunit::temp_dir)"
  # Fails in every first attempt.
  printf 'function test_flaky() { if [ -f "%s" ]; then rm "%s"; else : >"%s"; fi; assert_file_not_exists "%s"; }\n' \
    "$dir/seen" "$dir/seen" "$dir/seen" "$dir/seen" >"$dir/flaky_test.sh"

  for mode in --no-parallel --parallel; do
    _exit_code_of 1 "$mode" --output "$1" --filter nothing "$dir"
    _exit_code_of 0 "$mode" --output "$1" --filter nothing --pass-with-no-tests "$dir"
    _exit_code_of 0 "$mode" --output "$1" --retry 1 "$dir"
    _exit_code_of 1 "$mode" --output "$1" --retry 1 --fail-on-flaky "$dir"
  done
}

function provide_formats() {
  bashunit::data_set text
  bashunit::data_set tap
  bashunit::data_set json
  bashunit::data_set junit
}

function _exit_code_of() {
  local expected=$1 status=0
  shift
  run_bashunit "$@" >/dev/null 2>&1 || status=$?
  assert_same "$expected" "$status" "bashunit $*"
}
