#!/usr/bin/env bash

# Two functions write the result of a test: bashunit::state::export_subshell_context and, for a
# test that ended without one, bashunit::runner::capture_failure_to_slot. Both need the same
# fields. One function for both would be a call more for each test.

# Echoes the ordered field keys of a "##KEY=value##..." record, one per line.
function result_line_field_keys() {
  local rest="$1"
  local key
  while [ -n "$rest" ]; do
    case "$rest" in
    *"##"*) rest="${rest#*##}" ;;
    *) break ;;
    esac
    key="${rest%%=*}"
    case "$key" in
    "$rest") continue ;;
    esac
    printf '%s\n' "$key"
  done
}

function test_timeout_result_uses_the_same_field_layout_as_the_state_writer() {
  local canonical
  canonical="$(bashunit::state::export_subshell_context)"
  bashunit::runner::capture_failure_to_slot "" 124
  local timeout_line=$_BASHUNIT_RUNNER_EXEC_OUT

  assert_same \
    "$(result_line_field_keys "$canonical")" \
    "$(result_line_field_keys "$timeout_line")"
}

function test_timeout_result_reports_the_conventional_timed_out_exit_code() {
  bashunit::runner::capture_failure_to_slot "" 124
  bashunit::runner::extract_result_counts "$_BASHUNIT_RUNNER_EXEC_OUT"

  assert_same "124" "$_BASHUNIT_STATE_COUNTS_EXIT_CODE_OUT"
  assert_same "0" "$_BASHUNIT_STATE_COUNTS_FAILED_OUT"
  assert_same "0" "$_BASHUNIT_STATE_COUNTS_PASSED_OUT"
}
