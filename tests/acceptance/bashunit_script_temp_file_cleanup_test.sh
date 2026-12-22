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

# Cleanup stats one marker instead of expanding a glob over BASHUNIT_TEMP_DIR.
# That directory is shared and survives between runs, so anything an
# interrupted run left there used to be re-examined by every test of every
# later run -- and could never match, since the id carries the run's own $$.
#
# Deterministic guard rather than a timing one: a file the test wrote itself,
# named with its own id, is reachable *only* by scanning the directory. It
# surviving proves no scan happened. A test that used the helper still has its
# file removed, which is the behaviour that must not regress.
function test_cleanup_does_not_read_the_shared_temp_directory() {
  local fixture="tests/acceptance/fixtures/temp_marker_cleanup.sh"
  local spy_planted spy_handed
  spy_planted="$(bashunit::temp_file)"
  spy_handed="$(bashunit::temp_file)"

  local output
  output=$(MARKER_SPY_PLANTED="$spy_planted" MARKER_SPY_HANDED="$spy_handed" \
    ./bashunit --no-parallel "$fixture" 2>&1)

  assert_contains "2 passed" "$output"

  local planted handed
  planted="$(cat "$spy_planted")"
  handed="$(cat "$spy_handed")"

  assert_file_exists "$planted"
  assert_file_not_exists "$handed"

  rm -f "$planted"
}
