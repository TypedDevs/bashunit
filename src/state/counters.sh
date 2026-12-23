#!/usr/bin/env bash

# Test and assertion tallies: the _BASHUNIT_TESTS_*/_ASSERTIONS_* globals and their get/add accessors.

_BASHUNIT_TESTS_PASSED=0
_BASHUNIT_TESTS_FAILED=0
_BASHUNIT_TESTS_SKIPPED=0
_BASHUNIT_TESTS_INCOMPLETE=0
_BASHUNIT_TESTS_SNAPSHOT=0
_BASHUNIT_TESTS_RISKY=0
# Flaky is a facet of passed, not a seventh outcome: it counts tests already
# tallied in _BASHUNIT_TESTS_PASSED, so it must never be added to the total.
_BASHUNIT_TESTS_FLAKY=0
_BASHUNIT_ASSERTIONS_PASSED=0
_BASHUNIT_ASSERTIONS_FAILED=0
_BASHUNIT_ASSERTIONS_SKIPPED=0
_BASHUNIT_ASSERTIONS_INCOMPLETE=0
_BASHUNIT_ASSERTIONS_SNAPSHOT=0

function bashunit::state::get_tests_passed() {
  echo "$_BASHUNIT_TESTS_PASSED"
}

function bashunit::state::add_tests_passed() {
  ((_BASHUNIT_TESTS_PASSED++)) || true
}

function bashunit::state::get_tests_failed() {
  echo "$_BASHUNIT_TESTS_FAILED"
}

function bashunit::state::add_tests_failed() {
  ((_BASHUNIT_TESTS_FAILED++)) || true
}

function bashunit::state::get_tests_skipped() {
  echo "$_BASHUNIT_TESTS_SKIPPED"
}

function bashunit::state::add_tests_skipped() {
  ((_BASHUNIT_TESTS_SKIPPED++)) || true
}

function bashunit::state::get_tests_incomplete() {
  echo "$_BASHUNIT_TESTS_INCOMPLETE"
}

function bashunit::state::add_tests_incomplete() {
  ((_BASHUNIT_TESTS_INCOMPLETE++)) || true
}

function bashunit::state::get_tests_snapshot() {
  echo "$_BASHUNIT_TESTS_SNAPSHOT"
}

function bashunit::state::add_tests_snapshot() {
  ((_BASHUNIT_TESTS_SNAPSHOT++)) || true
}

function bashunit::state::get_tests_risky() {
  echo "$_BASHUNIT_TESTS_RISKY"
}

function bashunit::state::add_tests_risky() {
  ((_BASHUNIT_TESTS_RISKY++)) || true
}

function bashunit::state::get_tests_flaky() {
  echo "$_BASHUNIT_TESTS_FLAKY"
}

function bashunit::state::add_tests_flaky() {
  ((_BASHUNIT_TESTS_FLAKY++)) || true
}

function bashunit::state::add_assertions_passed() {
  # Cheap global test first: the function call only happens while a
  # bashunit::assert_once marker is open, keeping the per-assertion path flat.
  if [ "${_BASHUNIT_ASSERT_ONCE_ACTIVE:-0}" -eq 1 ]; then
    bashunit::assert::once_is_absorbing && return 0
  fi
  # One command for both, because this runs for every assertion.
  ((_BASHUNIT_ASSERTIONS_PASSED++, BASH_SUBSHELL == _BASHUNIT_STATE_SUBSHELL_DEPTH)) ||
    bashunit::state::leave_in_subshell passed 1
}

function bashunit::state::get_assertions_failed() {
  echo "$_BASHUNIT_ASSERTIONS_FAILED"
}

# File that says the running test failed, and the subshell depth of that test. The
# counters are lost when the test ends without writing its result.
_BASHUNIT_STATE_FAILURE_MARKER=""
_BASHUNIT_STATE_TEST_DEPTH=""

function bashunit::state::add_assertions_failed() {
  # First what failed before, in the order of the test.
  bashunit::state::collect_from_subshells
  ((_BASHUNIT_ASSERTIONS_FAILED++)) || true
  bashunit::state::leave_in_subshell failed 1
  bashunit::state::leave_failure_marker
}

function bashunit::state::leave_failure_marker() {
  local file=$_BASHUNIT_STATE_FAILURE_MARKER
  if bashunit::state::is_failure_of_test; then
    [ ! -f "$file" ] || file=$file.more
    : 2>/dev/null >"$file" || true
  fi
}

# Whether a failure counts here. Not when the test captures it, to look at its text.
function bashunit::state::is_failure_of_test() {
  [ -n "$_BASHUNIT_STATE_FAILURE_MARKER" ] &&
    { [ "$BASH_SUBSHELL" = "$_BASHUNIT_STATE_TEST_DEPTH" ] || bashunit::state::is_lost_in_subshell; }
}

# Keeps both values for the JSON report when the first failure of the test compared them.
# Arguments: $1 - expected, $2 - actual
function bashunit::state::leave_compared_values() {
  local file=$_BASHUNIT_STATE_FAILURE_MARKER
  if bashunit::reports::has_json && bashunit::state::is_failure_of_test && [ ! -f "$file.more" ]; then
    { builtin printf '%s_' "$2" >|"$file.actual" && builtin printf '%s_' "$1" >|"$file.expected"; } 2>/dev/null || true
  fi
}

# The first reason of each kind in the running test, for the reports.
_BASHUNIT_TEST_SKIP_REASON=""
_BASHUNIT_TEST_TODO_REASON=""

# Arguments: $1 - the reason, if any
function bashunit::state::add_assertions_skipped() {
  ((_BASHUNIT_ASSERTIONS_SKIPPED++)) || true
  bashunit::state::leave_in_subshell skipped 1
  if [ -n "${1-}" ]; then
    _BASHUNIT_TEST_SKIP_REASON=${_BASHUNIT_TEST_SKIP_REASON:-$1}
    bashunit::state::leave_text_in_subshell skip "$1"
  fi
}

# Arguments: $1 - what is left to do, if known
function bashunit::state::add_assertions_incomplete() {
  ((_BASHUNIT_ASSERTIONS_INCOMPLETE++)) || true
  bashunit::state::leave_in_subshell incomplete 1
  if [ -n "${1-}" ]; then
    _BASHUNIT_TEST_TODO_REASON=${_BASHUNIT_TEST_TODO_REASON:-$1}
    bashunit::state::leave_text_in_subshell todo "$1"
  fi
}

function bashunit::state::add_assertions_snapshot() {
  ((_BASHUNIT_ASSERTIONS_SNAPSHOT++)) || true
  bashunit::state::leave_in_subshell snapshot 1
}

