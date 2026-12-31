#!/usr/bin/env bash

# --- result-line layout contract ---------------------------------------------
# The "##KEY=value##" subshell result record has two writers:
# bashunit::state::export_subshell_context (canonical) and, for a test without one,
# bashunit::runner::capture_failure_to_slot. They live in different files, so a
# field added to one silently shortens the record the other emits, and the
# reader (state::decode_counts) then mis-parses timed-out and killed tests.
# Folding the two writers into one function would put a call on the per-test hot
# path that #762/#764 deliberately stripped; pinning the layout costs nothing at
# runtime and fails the moment the copies diverge.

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
