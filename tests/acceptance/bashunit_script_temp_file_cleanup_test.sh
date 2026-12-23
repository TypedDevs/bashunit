#!/usr/bin/env bash
# bashunit: no-parallel-tests

# @data_provider execution_modes
function test_script_temp_files_are_cleaned_up_after_test_run() {
  local mode="$1"
  # A temp root of its own: the shared one holds the files of any other run.
  local temp_root output
  temp_root="$(bashunit::temp_dir)"

  output=$(TMPDIR="$temp_root" run_bashunit "$mode" \
    tests/acceptance/fixtures/script_with_setup_temp_file.sh 2>&1)

  assert_contains "All tests passed" "$output"
  assert_directory_exists "$temp_root/bashunit-$EUID/bashunit/tmp"
  assert_empty "$(find "$temp_root" -name "*script-setup*")"
  # Empty directories stay, results of parallel workers must not.
  assert_empty "$(find "$temp_root" -type f)"
}

function execution_modes() {
  bashunit::data_set --no-parallel
  bashunit::data_set --parallel
}

# Cleanup stats one marker instead of expanding a glob over BASHUNIT_TEMP_DIR,
# which can hold the files of many test files.
#
# Deterministic guard rather than a timing one: a file the test wrote itself,
# named with its own id, is reachable *only* by scanning the directory. It
# surviving proves no scan happened. A test that used the helper still has its
# file removed, which is the behaviour that must not regress.
function test_cleanup_of_a_test_does_not_read_the_whole_folder() {
  local fixture="tests/acceptance/fixtures/temp_marker_cleanup.sh"
  local spy_planted spy_handed
  spy_planted="$(bashunit::temp_file)"
  spy_handed="$(bashunit::temp_file)"

  local output
  output=$(MARKER_SPY_PLANTED="$spy_planted" MARKER_SPY_HANDED="$spy_handed" \
    ./bashunit --no-parallel "$fixture" 2>&1)

  assert_contains "3 passed" "$output"

  # The end of the run deletes the folder.
  assert_file_not_exists "$(cat "$spy_planted")"
  assert_file_not_exists "$(cat "$spy_handed")"
}

# @data_provider provide_options_of_a_run
function test_a_run_leaves_no_temporary_files() {
  local dir
  dir="$(bashunit::temp_dir)"
  mkdir "$dir/tests" "$dir/tmp"
  cat >"$dir/bootstrap.sh" <<'SH'
FROM_BOOTSTRAP="$(bashunit::temp_file bootstrap)"
bashunit::temp_dir bootstrap_folder >/dev/null
bashunit::spy a_command
bashunit::mock_sequence another_command "echo 1" "echo 2"
SH
  cat >"$dir/tests/one_test.sh" <<'SH'
FROM_THE_TOP="$(bashunit::temp_file top)"
function set_up_before_script() { bashunit::temp_file before >/dev/null; bashunit::spy a_third; }
function set_up() { bashunit::temp_file set_up >/dev/null; }
function test_passing() { bashunit::temp_dir body >/dev/null; assert_file_exists "$FROM_THE_TOP"; }
function test_bootstrap() { assert_file_exists "$FROM_BOOTSTRAP"; }
function test_failing() { bashunit::temp_file body >/dev/null; assert_same $'1\n2' $'1\n3'; }
function tear_down_after_script() { bashunit::temp_file after >/dev/null; bashunit::temp_dir after >/dev/null; }
SH

  # shellcheck disable=SC2086 # Several options.
  TMPDIR="$dir/tmp" ./bashunit --skip-env-file $1 --env "$dir/bootstrap.sh" "$dir/tests" >/dev/null 2>&1 || true

  assert_empty "$(find "$dir/tmp" -type f)"
  assert_is_directory_empty "$dir/tmp/bashunit-$EUID/bashunit/tmp"
}

function provide_options_of_a_run() {
  bashunit::data_set "--no-parallel"
  bashunit::data_set "--parallel"
  bashunit::data_set "--no-parallel --test-timeout 20 --retry 1"
  bashunit::data_set "--no-parallel --coverage --coverage-paths src/util"
  bashunit::data_set "--no-parallel --filter no_such_test"
  bashunit::data_set "--list --parallel"
  bashunit::data_set "--list --coverage --coverage-paths src/util"
}
