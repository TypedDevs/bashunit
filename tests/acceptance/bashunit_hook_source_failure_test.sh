#!/usr/bin/env bash
set -euo pipefail

function test_bashunit_when_tear_down_sources_nonexistent_file() {
  local test_file=./tests/acceptance/fixtures/test_bashunit_when_teardown_sources_nonexistent_file.sh

  local actual_raw
  local exit_code=0
  actual_raw="$(run_bashunit --no-parallel --detailed "$test_file")" || exit_code=$?

  local actual
  actual="$(printf "%s" "$actual_raw" | strip_ansi)"

  assert_contains "failed" "$actual"
  assert_general_error "" "" "$exit_code"
}

function test_bashunit_when_set_up_before_script_sources_nonexistent_file() {
  local test_file=./tests/acceptance/fixtures/test_bashunit_when_setup_before_script_sources_nonexistent_file.sh

  local actual_raw
  local exit_code=0
  actual_raw="$(run_bashunit --no-parallel --detailed "$test_file")" || exit_code=$?

  local actual
  actual="$(printf "%s" "$actual_raw" | strip_ansi)"

  assert_contains "failed" "$actual"
  assert_general_error "" "" "$exit_code"
}

function test_bashunit_when_tear_down_after_script_sources_nonexistent_file() {
  local test_file=./tests/acceptance/fixtures/test_bashunit_when_teardown_after_script_sources_nonexistent_file.sh

  local actual_raw
  local exit_code=0
  actual_raw="$(run_bashunit --no-parallel --detailed "$test_file")" || exit_code=$?

  local actual
  actual="$(printf "%s" "$actual_raw" | strip_ansi)"

  assert_contains "failed" "$actual"
  assert_general_error "" "" "$exit_code"
}

# Without a message, the size tells a file that was cut off from one whose last command failed.
function test_a_silent_source_failure_reports_the_file_size() {
  local fixture
  fixture="$(bashunit::temp_file silent_source).sh"
  printf 'function test_x() { assert_same 1 1; }\nfalse\n' >"$fixture"

  local actual
  set +e
  actual="$(run_bashunit --no-parallel "$fixture" 2>&1)"
  set -e

  assert_contains "no stderr" "$(printf '%s' "$actual" | strip_ansi)"
  assert_contains "bytes" "$(printf '%s' "$actual" | strip_ansi)"
}

# The bashunit::temp_file a fixture creates at its top level before it fails to
# source. Echoed whether or not the run swept it, so the caller can assert on it.
# Arguments: $@ - the flags to run bashunit with
function _script_temp_file_of_failed_source() {
  local fixture leak_record
  fixture="$(bashunit::temp_file source_failure_sweep).sh"
  leak_record="$(bashunit::temp_file source_failure_sweep_record)"
  {
    printf 'printf "%%s\\n" "$(bashunit::temp_file leaky)" >"$LEAK_RECORD"\n'
    printf 'function test_x() { assert_same 1 1; }\n'
    printf 'false\n'
  } >"$fixture"

  set +e
  LEAK_RECORD="$leak_record" run_bashunit "$@" "$fixture" >/dev/null 2>&1
  set -e

  cat "$leak_record"
}

# What stands above the failure has already run, so the file can have temporary files.
function test_a_source_failure_sweeps_the_files_script_temp_files() {
  local leaked
  leaked="$(_script_temp_file_of_failed_source --no-parallel)"

  # Without this the next assertion passes vacuously: an empty path is no file.
  assert_not_empty "$leaked"
  assert_file_not_exists "$leaked"
}

# --list has no workers, so the end of the run does not delete the files of --parallel.
function test_a_source_failure_sweeps_its_temp_files_under_parallel_list() {
  local leaked
  leaked="$(_script_temp_file_of_failed_source --parallel --list)"

  assert_not_empty "$leaked"
  assert_file_not_exists "$leaked"
}
