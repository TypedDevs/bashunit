#!/usr/bin/env bash
set -euo pipefail

function set_up_before_script() {
  TEST_FILE="tests/acceptance/fixtures/tests_path/a_test.sh"
}

# `[ n -lt abc ]` is an error and not false, so on Bash 3 the wait for a worker would never end.
function test_bashunit_fails_when_jobs_is_not_a_number() {
  local ec=0
  local output
  output=$(run_bashunit --jobs abc "$TEST_FILE" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "--jobs" "$output"
}

function test_bashunit_fails_when_jobs_is_negative() {
  local ec=0
  local output
  output=$(run_bashunit --jobs -5 "$TEST_FILE" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
}

function test_bashunit_fails_when_retry_is_not_a_number() {
  local ec=0
  local output
  output=$(run_bashunit --retry abc "$TEST_FILE" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "--retry" "$output"
}

function test_bashunit_fails_when_test_timeout_is_not_a_number() {
  local ec=0
  local output
  output=$(run_bashunit --test-timeout abc "$TEST_FILE" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "--test-timeout" "$output"
}

function test_bashunit_fails_when_coverage_min_is_not_a_number() {
  local ec=0
  local output
  output=$(run_bashunit --coverage-min abc "$TEST_FILE" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "--coverage-min" "$output"
}

function test_bashunit_fails_when_output_format_is_unsupported() {
  local ec=0
  local output
  output=$(run_bashunit --output nonsense "$TEST_FILE" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "--output" "$output"
}

# Settings from the environment do not pass the parser of the options.
function test_bashunit_fails_when_parallel_jobs_env_var_is_not_a_number() {
  local ec=0
  local output
  output=$(BASHUNIT_PARALLEL_JOBS=abc run_bashunit --parallel "$TEST_FILE" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "BASHUNIT_PARALLEL_JOBS" "$output"
}

# These have no option.
function test_bashunit_fails_when_coverage_threshold_high_env_var_is_not_a_number() {
  local ec=0
  local output
  # An empty value in .env does not replace it.
  output=$(BASHUNIT_COVERAGE_THRESHOLD_HIGH=abc ./bashunit --coverage "$TEST_FILE" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "BASHUNIT_COVERAGE_THRESHOLD_HIGH" "$output"
}

function test_bashunit_fails_when_coverage_threshold_low_env_var_is_not_a_number() {
  local ec=0
  local output
  output=$(BASHUNIT_COVERAGE_THRESHOLD_LOW=abc ./bashunit --coverage "$TEST_FILE" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "BASHUNIT_COVERAGE_THRESHOLD_LOW" "$output"
}

# @data_provider provide_number_options
function test_bashunit_fails_when_a_number_is_too_large() {
  local ec=0 output
  output=$(run_bashunit "$1" 99999999999999999999 "$TEST_FILE" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "($1) must be a non-negative integer up to $2, got '99999999999999999999'." "$output"
}

function provide_number_options() {
  bashunit::data_set --jobs "999999999 or auto"
  bashunit::data_set --retry 999999999
  bashunit::data_set --repeat 999999999
  bashunit::data_set --test-timeout 999999999
  bashunit::data_set --coverage-min 999999999
  bashunit::data_set --seed 9223372036854775807
}

function test_bashunit_reads_leading_zeros_as_decimal() {
  local ec=0 output
  output=$(run_bashunit --jobs 08 --retry 08 --repeat 01 --test-timeout 09 --seed 08 "$TEST_FILE" 2>&1) || ec=$?

  assert_successful_code "" "" "$ec"
  assert_contains "8" "$(printf '%s\n' "$output" | grep "Randomized with seed")"
  assert_contains "All tests passed" "$output"
}

function test_bashunit_accepts_a_time_in_nanoseconds_as_the_seed() {
  assert_contains "1798709812123456789" "$(run_bashunit --seed 1798709812123456789 "$TEST_FILE" 2>&1)"
}

# @data_provider provide_unusable_profile_counts
function test_bashunit_fails_when_the_profile_count_is_unusable() {
  local ec=0 output
  output=$(BASHUNIT_PROFILE_COUNT=$1 run_bashunit --profile "$TEST_FILE" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "Error: BASHUNIT_PROFILE_COUNT must be $2, got '$1'." "$output"
}

# Another tool can use the name for something else.
# @data_provider provide_profile_counts_of_other_tools
function test_bashunit_takes_the_default_for_an_unusable_profile_count_without_the_prefix() {
  local ec=0 output
  unset BASHUNIT_PROFILE_COUNT
  output=$(PROFILE_COUNT=$1 ./bashunit --skip-env-file --verbose --profile "$TEST_FILE" 2>&1) || ec=$?

  assert_same 0 "$ec"
  assert_contains "Slowest tests" "$output"
  assert_not_contains "illegal line count" "$output"
}

function provide_profile_counts_of_other_tools() {
  bashunit::data_set all
  bashunit::data_set 0
  bashunit::data_set 99999999999999999999
}

function test_bashunit_uses_a_profile_count_without_the_prefix() {
  local output
  unset BASHUNIT_PROFILE_COUNT
  output=$(PROFILE_COUNT=01 ./bashunit --skip-env-file --profile tests/acceptance/fixtures/tests_path 2>&1) || true

  assert_same 1 "$(printf '%s\n' "$output" | sed -n '/Slowest tests/,$p' | grep -c "(tests/acceptance/")"
}

function provide_unusable_profile_counts() {
  bashunit::data_set abc "a non-negative integer"
  bashunit::data_set 0 "at least 1"
}

function test_bashunit_checks_the_numbers_from_the_default_bootstrap_file() {
  local dir ec=0 output bin="$PWD/bashunit"
  dir="$(bashunit::temp_dir)"
  mkdir "$dir/tests"
  printf 'BASHUNIT_RETRY=abc\n' >"$dir/tests/bootstrap.sh"
  printf 'function test_with_bootstrap() { assert_same 1 1; }\n' >"$dir/tests/a_test.sh"

  output=$(cd "$dir" && "$bin" tests 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "BASHUNIT_RETRY (--retry) must be a non-negative integer, got 'abc'." "$output"
}

function test_bashunit_still_accepts_valid_option_values() {
  local ec=0
  local output
  output=$(run_bashunit --jobs 2 --retry 0 --test-timeout 0 "$TEST_FILE" 2>&1) || ec=$?

  assert_successful_code "" "" "$ec"
  assert_contains "All tests passed" "$output"
}

function test_bashunit_still_accepts_jobs_auto() {
  local ec=0
  local output
  output=$(run_bashunit --jobs auto "$TEST_FILE" 2>&1) || ec=$?

  assert_successful_code "" "" "$ec"
  assert_contains "All tests passed" "$output"
}

# Arguments: $1 - the file for the setting, $@ - options
function _jobs_of_a_run_with_auto() {
  local file=$1 dir bin="$PWD/bashunit"
  shift
  dir="$(bashunit::temp_dir)"
  # The outer run can export it, and the environment wins over .bashunitrc.
  unset BASHUNIT_PARALLEL_JOBS BASHUNIT_PARALLEL_RUN
  printf 'BASHUNIT_PARALLEL_JOBS=auto\n' >"$dir/$file"
  printf 'function test_jobs() { echo "$BASHUNIT_PARALLEL_JOBS" >jobs; assert_true true; }\n' >"$dir/a_test.sh"
  (cd "$dir" && "$bin" "$@" a_test.sh 2>&1) || true
  cat "$dir/jobs"
}

# @data_provider provide_setting_files
function test_bashunit_accepts_auto_for_the_jobs_setting() {
  local output
  output=$(_jobs_of_a_run_with_auto "$1" --parallel)

  assert_contains "1 passed" "$output"
  assert_same "$(bashunit::check_os::nproc)" "${output##*$'\n'}"

  assert_contains "1 passed" "$(_jobs_of_a_run_with_auto "$1" --no-parallel)"
}

function provide_setting_files() {
  bashunit::data_set .env
  bashunit::data_set .bashunitrc
}

function test_bashunit_names_auto_when_the_jobs_setting_is_wrong() {
  assert_contains "Error: BASHUNIT_PARALLEL_JOBS (--jobs) must be a non-negative integer or auto, got 'many'." \
    "$(BASHUNIT_PARALLEL_JOBS=many run_bashunit "$TEST_FILE" 2>&1 || true)"
}

function test_bashunit_still_accepts_tap_output() {
  local ec=0
  local output
  output=$(run_bashunit --output tap "$TEST_FILE" 2>&1) || ec=$?

  assert_successful_code "" "" "$ec"
  assert_contains "TAP version 13" "$output"
}

# The value is optional.
function test_coverage_report_without_a_value_uses_the_default_path() {
  local dir output
  dir="$(bashunit::temp_dir)"

  # The path first, because it would be the value.
  output=$(cd "$dir" && "$OLDPWD/bashunit" --env "$OLDPWD/$TEST_ENV_FILE" \
    "$OLDPWD/$TEST_FILE" --coverage --coverage-report 2>&1) || true

  assert_not_contains "unbound variable" "$output"
  assert_file_exists "$dir/coverage/lcov.info"
}

function test_coverage_report_does_not_swallow_the_next_flag_as_its_value() {
  local dir output
  dir="$(bashunit::temp_dir)"

  output=$(cd "$dir" && "$OLDPWD/bashunit" --env "$OLDPWD/$TEST_ENV_FILE" \
    --coverage --coverage-report --no-color "$OLDPWD/$TEST_FILE" 2>&1) || true

  assert_not_contains "unbound variable" "$output"
  assert_not_contains "No such file or directory" "$output"
  assert_file_exists "$dir/coverage/lcov.info"
}

function test_bashunit_debug_without_a_file_runs_the_test_path() {
  local dir before output ec=0
  dir="$(bashunit::temp_dir)"
  printf 'function test_debug_existing_file() { assert_same 1 1; }\n' >"$dir/sample_test.sh"
  before="$(cksum <"$dir/sample_test.sh")"
  output="$dir/output.log"

  BASHUNIT_DEFAULT_PATH="$dir" ./bashunit --skip-env-file --no-color \
    --debug "$dir/sample_test.sh" >"$output" 2>&1 || ec=$?

  assert_same "$before" "$(cksum <"$dir/sample_test.sh")"
  assert_successful_code "" "" "$ec"
  assert_file_contains "$output" "1 passed"
}

function test_bashunit_debug_without_a_file_runs_the_test_directory() {
  local dir output ec=0
  dir="$(bashunit::temp_dir)"
  printf 'function test_debug_existing_directory() { assert_same 1 1; }\n' >"$dir/sample_test.sh"
  output="$dir/output.log"

  BASHUNIT_DEFAULT_PATH="$dir" ./bashunit --skip-env-file --no-color --debug "$dir" >"$output" 2>&1 || ec=$?

  assert_successful_code "" "" "$ec"
  assert_file_contains "$output" "1 passed"
  assert_file_not_contains "$output" "$dir: "
}

function test_bashunit_debug_writes_to_a_new_trace_file() {
  local dir ec=0
  dir="$(bashunit::temp_dir)"
  printf 'function test_debug_new_trace_file() { assert_same 1 1; }\n' >"$dir/sample_test.sh"

  ./bashunit --skip-env-file --no-color --debug "$dir/trace.log" "$dir/sample_test.sh" >/dev/null 2>&1 || ec=$?

  assert_successful_code "" "" "$ec"
  assert_file_exists "$dir/trace.log"
  assert_file_contains "$dir/trace.log" "1 passed"
  assert_file_contains "$dir/trace.log" "+ "
}

function test_bashunit_debug_as_the_last_argument_keeps_tracing_to_the_terminal() {
  local dir output ec=0
  dir="$(bashunit::temp_dir)"
  printf 'function test_debug_last_argument() { assert_same 1 1; }\n' >"$dir/sample_test.sh"
  output="$dir/output.log"

  ./bashunit --skip-env-file --no-color "$dir/sample_test.sh" --debug >"$output" 2>&1 || ec=$?

  assert_successful_code "" "" "$ec"
  assert_file_contains "$output" "1 passed"
  assert_file_contains "$output" "+ "
}
