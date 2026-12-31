#!/usr/bin/env bash
set -euo pipefail

# Up to 0.x, `VERBOSE` was the same as `BASHUNIT_VERBOSE`, so a tool that set it for itself
# changed the run.

function set_up_before_script() {
  BASHUNIT_BIN="$PWD/bashunit"
}

function set_up() {
  DIR="$(bashunit::temp_dir)"
  # As for a run that no other one has started
  unset _BASHUNIT_GHA_ANNOTATIONS_CLAIMED
  # The outer run can export them.
  unset BASHUNIT_VERBOSE BASHUNIT_COVERAGE BASHUNIT_DEFAULT_PATH BASHUNIT_SIMPLE_OUTPUT
  export BASHUNIT_GHA_ANNOTATIONS=never GITHUB_STEP_SUMMARY=""
  printf 'function test_unprefixed_name() { assert_true true; }\n' >"$DIR/a_test.sh"
}

# Leaves the two streams in $DIR/out and $DIR/err.
function run_in_dir() {
  (cd "$DIR" && "$BASHUNIT_BIN" "$@" >"$DIR/out" 2>"$DIR/err")
}

function test_a_name_without_the_prefix_changes_nothing() {
  # Each of these would fail the run or change its output.
  export DEFAULT_PATH=/no/such/path BOOTSTRAP=other-tool TEST_TIMEOUT=abc COVERAGE=true COVERAGE_MIN=100 \
    OUTPUT_FORMAT=tap PROFILE_COUNT=all PARALLEL_RUN=1 SHOW_HEADER=false
  mkdir "$DIR/tests"
  mv "$DIR/a_test.sh" "$DIR/tests/a_test.sh"

  run_in_dir --no-color

  assert_file_contains "$DIR/out" "bashunit - "
  assert_file_contains "$DIR/out" "1 passed, 1 total"
  assert_file_not_contains "$DIR/out" "Coverage"
}

function test_one_line_names_all_of_them() {
  VERBOSE=1 COVERAGE=true run_in_dir a_test.sh

  assert_same "bashunit ignores COVERAGE, VERBOSE. Use BASHUNIT_COVERAGE, BASHUNIT_VERBOSE." \
    "$(cat "$DIR/err")"
  assert_file_not_contains "$DIR/out" "ignores"
}

function test_nothing_is_said_when_the_setting_has_a_value() {
  VERBOSE=1 BASHUNIT_VERBOSE=false run_in_dir a_test.sh

  assert_empty "$(cat "$DIR/err")"
}

function test_an_empty_setting_has_no_value() {
  VERBOSE=true BASHUNIT_VERBOSE="" run_in_dir a_test.sh

  assert_file_contains "$DIR/err" "bashunit ignores VERBOSE."
}

function test_the_line_can_be_switched_off() {
  printf 'VERBOSE=true\nBASHUNIT_NO_DEPRECATION_WARNINGS=true\n' >"$DIR/.env"

  run_in_dir a_test.sh

  assert_empty "$(cat "$DIR/err")"
}

# @data_provider provide_files
function test_the_files_of_the_project_are_no_exception() {
  printf 'SIMPLE_OUTPUT=true\nVERBOSE=true\n' >"$DIR/$1"

  run_in_dir --no-color a_test.sh

  assert_file_contains "$DIR/err" "bashunit ignores SIMPLE_OUTPUT, VERBOSE."
  assert_file_contains "$DIR/out" "Passed: Unprefixed name"
  assert_file_not_contains "$DIR/out" "BASHUNIT_DEFAULT_PATH"
}

function provide_files() {
  bashunit::data_set .env
  bashunit::data_set .bashunitrc
}

# @data_provider provide_modes
function test_the_line_comes_once_with_workers_and_nested_runs() {
  local i
  for i in 1 2 3; do
    printf 'function test_starts_a_run_%s() { assert_empty "$("%s" "%s/inner.sh" 2>&1 >/dev/null)"; }\n' \
      "$i" "$BASHUNIT_BIN" "$DIR" >"$DIR/n${i}_test.sh"
  done
  printf 'function test_in_a_nested_run() { assert_true true; }\n' >"$DIR/inner.sh"

  VERBOSE=1 run_in_dir "$1" --output json .

  assert_same 1 "$(grep -c "bashunit ignores" "$DIR/err")"
  assert_same "{" "$(head -n 1 "$DIR/out")"
}

function provide_modes() {
  bashunit::data_set --parallel
  bashunit::data_set --no-parallel
}

function test_no_color_is_no_name_of_bashunit() {
  NO_COLOR=1 run_in_dir a_test.sh

  assert_empty "$(cat "$DIR/err")"
}
