#!/usr/bin/env bash
set -euo pipefail

# Any other value than `true` would count as false, so BASHUNIT_SANDBOX=1 would be no sandbox.

function set_up_before_script() {
  BASHUNIT_BIN="$PWD/bashunit"
}

function set_up() {
  DIR="$(bashunit::temp_dir)"
  printf 'function test_boolean_setting() { assert_true true; }\n' >"$DIR/a_test.sh"
  printf 'function bench_boolean_setting() { :; }\n' >"$DIR/a_bench.sh"
}

function run_in_dir() {
  (cd "$DIR" && "$BASHUNIT_BIN" "$@" 2>&1)
}

# @data_provider provide_other_values
function test_a_boolean_setting_with_another_value_fails_the_run() {
  local ec=0 output
  output=$(BASHUNIT_SANDBOX=$1 run_in_dir a_test.sh) || ec=$?

  assert_same 1 "$ec"
  assert_contains "Error: BASHUNIT_SANDBOX must be true or false, got '$1'." "$output"
}

function provide_other_values() {
  bashunit::data_set 1
  bashunit::data_set 0
  bashunit::data_set yes
  bashunit::data_set TRUE
  bashunit::data_set "true "
}

# @data_provider provide_usable_values
function test_a_boolean_setting_with_a_usable_value_runs() {
  local ec=0
  BASHUNIT_SHOW_SKIPPED=$1 run_in_dir a_test.sh >/dev/null || ec=$?

  assert_same 0 "$ec"
}

function provide_usable_values() {
  bashunit::data_set true
  bashunit::data_set false
  bashunit::data_set ""
}

function test_the_time_setting_has_a_third_value() {
  local ec=0 output
  output=$(BASHUNIT_SHOW_EXECUTION_TIME=1 run_in_dir a_test.sh) || ec=$?
  assert_same 1 "$ec"
  assert_contains "Error: BASHUNIT_SHOW_EXECUTION_TIME must be true, false or auto, got '1'." "$output"

  ec=0
  BASHUNIT_SHOW_EXECUTION_TIME=auto run_in_dir a_test.sh >/dev/null || ec=$?
  assert_same 0 "$ec"
}

function test_a_benchmark_needs_usable_boolean_settings_too() {
  local ec=0 output
  output=$(BASHUNIT_SIMPLE_OUTPUT=on run_in_dir bench a_bench.sh) || ec=$?

  assert_same 1 "$ec"
  assert_contains "Error: BASHUNIT_SIMPLE_OUTPUT must be true or false, got 'on'." "$output"
}

# The check comes after the options, which can replace the value.
function test_an_option_replaces_an_unusable_setting() {
  local ec=0
  BASHUNIT_SIMPLE_OUTPUT=on run_in_dir --simple a_test.sh >/dev/null || ec=$?

  assert_same 0 "$ec"
}

function test_the_error_shows_a_windows_line_end() {
  bashunit::skip_if "bashunit::check_os::is_windows" "Git Bash drops the carriage return, so the setting works"
  assert_contains "Error: BASHUNIT_VERBOSE must be true or false, got 'true\\r'." \
    "$(export BASHUNIT_VERBOSE=$'true\r' && run_in_dir a_test.sh)"
}

# Other tools use these names, too.
# @data_provider provide_unprefixed_names
function test_a_name_without_the_prefix_does_not_stop_the_run() {
  local ec=0 output
  output=$(export "$1=1" && run_in_dir a_test.sh) || ec=$?

  assert_same 0 "$ec"
  assert_contains "1 passed" "$output"
}

function provide_unprefixed_names() {
  bashunit::data_set VERBOSE
  bashunit::data_set COVERAGE
  bashunit::data_set NO_COLOR
  bashunit::data_set SHOW_EXECUTION_TIME
}

function test_a_name_without_the_prefix_does_not_stop_a_nested_run() {
  # An empty entry in .env exports the name with the prefix.
  printf 'BASHUNIT_VERBOSE=\n' >"$DIR/.env"
  printf 'function test_outer() { assert_successful_code "$("%s" b_test.sh)"; }\n' "$BASHUNIT_BIN" >"$DIR/a_test.sh"
  printf 'function test_inner() { assert_true true; }\n' >"$DIR/b_test.sh"

  local ec=0
  VERBOSE=1 run_in_dir a_test.sh >/dev/null || ec=$?

  assert_same 0 "$ec"
}

# @data_provider provide_bashunitrc_values
function test_bashunitrc_ignores_what_a_shell_ignores_behind_a_value() {
  # The outer run can export it, and the environment wins over the file.
  unset BASHUNIT_DEFAULT_PATH
  printf 'BASHUNIT_DEFAULT_PATH=%b\n' "$1" >"$DIR/.bashunitrc"

  assert_same "$2" "$(cd "$DIR" && "$BASHUNIT_BIN" --verbose a_test.sh 2>&1 |
    sed -n 's/^BASHUNIT_DEFAULT_PATH: *\(.*\)$/[\1]/p')"
}

function provide_bashunitrc_values() {
  bashunit::data_set 'lib' '[lib]'
  bashunit::data_set 'lib  \t' '[lib]'
  bashunit::data_set 'lib\r' '[lib]'
  bashunit::data_set 'lib  # the tests' '[lib]'
  bashunit::data_set '"my lib"\r' '[my lib]'
  bashunit::data_set '"my #lib"' '[my #lib]'
  bashunit::data_set '"my #lib"  # the tests' '[my #lib]'
  bashunit::data_set 'my lib' '[my lib]'
  bashunit::data_set 'lib#1' '[lib#1]'
  bashunit::data_set '   # the default' '[tests]'
}

function test_the_default_bootstrap_file_needs_usable_settings_too() {
  mkdir "$DIR/tests"
  printf 'BASHUNIT_STRICT_MODE=yes\n' >"$DIR/tests/bootstrap.sh"

  local ec=0 output
  output=$(run_in_dir a_test.sh) || ec=$?
  assert_same 1 "$ec"
  assert_contains "Error: BASHUNIT_STRICT_MODE must be true or false, got 'yes'." "$output"
}
