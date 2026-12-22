#!/usr/bin/env bash

# The runner reads the result of every attempt, and the parent the file of every worker. Both
# use the reader that is next to the writer.

function _counts() {
  local status=0
  bashunit::state::decode_counts "$1" || status=$?
  COUNTS="$_BASHUNIT_STATE_COUNTS_FAILED_OUT $_BASHUNIT_STATE_COUNTS_PASSED_OUT"
  COUNTS="$COUNTS $_BASHUNIT_STATE_COUNTS_SKIPPED_OUT $_BASHUNIT_STATE_COUNTS_INCOMPLETE_OUT"
  COUNTS="$COUNTS $_BASHUNIT_STATE_COUNTS_SNAPSHOT_OUT $_BASHUNIT_STATE_COUNTS_EXIT_CODE_OUT, status $status"
}

# @data_provider provide_results
function test_decode_counts() {
  _counts "$2"

  assert_same "$1" "$COUNTS"
}

function provide_results() {
  local counts="##ASSERTIONS_FAILED=1##ASSERTIONS_PASSED=2##ASSERTIONS_SKIPPED=3"
  counts="$counts##ASSERTIONS_INCOMPLETE=4##ASSERTIONS_SNAPSHOT=5##TEST_EXIT_CODE=6"
  bashunit::data_set "1 2 3 4 5 6, status 0" "$counts##TEST_HOOK_FAILURE=##TEST_OUTPUT=dGV4dA==##"
  bashunit::data_set "1 2 3 4 5 6, status 0" "$counts##"
  bashunit::data_set "1 2 3 4 5 6, status 0" "text of the test$counts##TEST_RETRIES=7##"
  # A test can print the result of another run in front of its own.
  bashunit::data_set "1 2 3 4 5 6, status 0" \
    "${counts//=[1-6]/=9}##TEST_HOOK_FAILURE=##TEST_OUTPUT=dGV4dA==##$counts##TEST_HOOK_FAILURE=##"
  # A counter that is not there is zero, and the order does not matter.
  bashunit::data_set "2 3 0 0 0 0, status 0" "##ASSERTIONS_PASSED=3##ASSERTIONS_FAILED=2##TEST_EXIT_CODE=0##"
  bashunit::data_set "0 0 0 0 4 0, status 0" "##ASSERTIONS_SNAPSHOT=4##"
  bashunit::data_set "0 0 0 0 0 0, status 0" ""
  # What is left of a worker that did not write a result. It fails the test.
  bashunit::data_set "0 0 0 0 0 1, status 1" "bash: line 3: syntax error near unexpected token"
  bashunit::data_set "0 0 0 0 0 1, status 1" "##ASSERTIONS_PASSED=2##ASSERTIONS_FAILED=oops##"
}

function test_decode_counts_reads_what_the_state_writes() {
  _counts "$(_write_a_result)"

  assert_same "1 2 3 4 5 6, status 0" "$COUNTS"
}

function _write_a_result() {
  local _BASHUNIT_ASSERTIONS_FAILED=1 _BASHUNIT_ASSERTIONS_PASSED=2 _BASHUNIT_ASSERTIONS_SKIPPED=3
  local _BASHUNIT_ASSERTIONS_INCOMPLETE=4 _BASHUNIT_ASSERTIONS_SNAPSHOT=5 _BASHUNIT_TEST_EXIT_CODE=6
  local _BASHUNIT_TEST_OUTPUT="##ASSERTIONS_FAILED=9##"
  bashunit::state::export_subshell_context
}

function test_decode_counts_changes_no_total() {
  local before="$_BASHUNIT_ASSERTIONS_FAILED $_BASHUNIT_ASSERTIONS_PASSED $_BASHUNIT_TEST_EXIT_CODE"

  bashunit::state::decode_counts "##ASSERTIONS_FAILED=9##ASSERTIONS_PASSED=9##TEST_EXIT_CODE=9##"

  assert_same "$before" "$_BASHUNIT_ASSERTIONS_FAILED $_BASHUNIT_ASSERTIONS_PASSED $_BASHUNIT_TEST_EXIT_CODE"
}

# On Bash 3, searching in the text behind the counters takes long.
function test_decode_counts_is_fast_for_a_long_result() {
  local text i
  text="$(printf '%020000d' 0)"

  measure_cpu _decode_many "##ASSERTIONS_FAILED=1##ASSERTIONS_PASSED=2##TEST_HOOK_FAILURE=##TEST_OUTPUT=$text##"

  assert_same "1 2" "$_BASHUNIT_STATE_COUNTS_FAILED_OUT $_BASHUNIT_STATE_COUNTS_PASSED_OUT"
  assert_less_than 5 "$CPU_SECONDS"
}

function _decode_many() {
  local i
  for ((i = 0; i < 50; i++)); do bashunit::state::decode_counts "$1"; done
}
