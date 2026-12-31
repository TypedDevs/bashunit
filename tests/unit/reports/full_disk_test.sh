#!/usr/bin/env bash

# shellcheck disable=SC2034 # The writers read these variables

function set_up() {
  isolate_report_state
}

function tear_down() {
  restore_report_state
}

# A limit for the size of a file stands in for a disk that is full in the middle of a report.
# Arguments: $1 - the limit in KB, or unlimited, $2 - the status of the tests, $3 - the writer
function _write_with_limit() {
  local i
  BASHUNIT_REPORT_TAP=report BASHUNIT_COVERAGE=false
  for ((i = 1; i <= 100; i++)); do
    bashunit::reports::add_test a_test.sh "A test with a long name $i" 1 1 "$2" "$2"
  done
  # Without a row for it, some reports end with a part that writes nothing.
  bashunit::reports::add_test a_test.sh "The last test" 1 1 passed
  (
    trap '' XFSZ
    ulimit -f "$1"
    "$3" "$_TEMP_OUTPUT_FILE" 2>/dev/null
  )
}

# @data_provider provide_writers
function test_a_writer_notices_that_the_disk_is_full_in_the_middle_of_a_report() {
  bashunit::skip_if bashunit::check_os::is_windows "Git Bash has no limit for the size of a file"
  local status=0
  _write_with_limit 2 "$1" "$2" || status=$?

  assert_not_same 0 "$status"
  assert_file_not_contains "$_TEMP_OUTPUT_FILE" "The last test"
}

# @data_provider provide_writers
function test_a_writer_returns_zero_for_a_whole_report() {
  local status=0
  _write_with_limit unlimited "$1" "$2" || status=$?

  assert_same 0 "$status"
}

function provide_writers() {
  bashunit::data_set passed bashunit::reports::generate_report_tap
  bashunit::data_set failed bashunit::reports::generate_report_tap
  bashunit::data_set passed bashunit::reports::generate_report_json
  bashunit::data_set passed bashunit::reports::generate_junit_xml
  bashunit::data_set failed bashunit::reports::generate_report_md
  bashunit::data_set incomplete bashunit::reports::generate_gha_log
}
