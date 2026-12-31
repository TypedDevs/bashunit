#!/usr/bin/env bash
# shellcheck disable=SC2317,SC2034 # The module reads these variables

function set_up() {
  isolate_coverage_state
}

function tear_down() {
  restore_coverage_state
}

function test_coverage_get_tracked_files_returns_empty_when_no_file() {
  _BASHUNIT_COVERAGE_TRACKED_FILES=""

  local result
  result=$(bashunit::coverage::get_tracked_files)

  assert_empty "$result"
}

# BASHUNIT_COVERAGE_PATHS is emptied first: init seeds the tracked list from it
# now (#1053), and this asserts on exactly what the test itself wrote.
function test_coverage_get_tracked_files_returns_sorted_unique() {
  BASHUNIT_COVERAGE="true"
  local original_paths="${BASHUNIT_COVERAGE_PATHS:-}"
  BASHUNIT_COVERAGE_PATHS=""
  bashunit::coverage::init
  BASHUNIT_COVERAGE_PATHS="$original_paths"

  {
    echo "/path/to/b.sh"
    echo "/path/to/a.sh"
    echo "/path/to/b.sh"
  } >>"$_BASHUNIT_COVERAGE_TRACKED_FILES"

  local result
  result=$(bashunit::coverage::get_tracked_files | tr '\n' ' ')

  # Should be sorted and unique
  assert_equals "/path/to/a.sh /path/to/b.sh " "$result"
}

# === Path to filename tests ===

function test_coverage_path_to_filename_converts_slashes() {
  cd /tmp || return
  bashunit::coverage::path_to_filename_to_slot '/tmp/src/lib/utils.sh'
  assert_equals 'src_lib_utils_sh' "$_BASHUNIT_COVERAGE_SAFE_NAME_OUT"
}

function test_coverage_path_to_filename_handles_dots() {
  cd /tmp || return
  bashunit::coverage::path_to_filename_to_slot '/tmp/test.spec.sh'
  assert_equals 'test_spec_sh' "$_BASHUNIT_COVERAGE_SAFE_NAME_OUT"
}
