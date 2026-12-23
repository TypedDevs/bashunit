#!/usr/bin/env bash
# bashunit: errexit

# Fixture: the tests end at the first command that fails.

function test_command_that_fails_in_the_middle() {
  false
  assert_same "unreachable" "reached"
}

function test_condition_that_fails_in_the_middle() {
  [ "$LOG" = "" ]
  assert_same "unreachable" "reached"
}

function test_assertion_that_fails_in_the_middle() {
  assert_same "expected" "actual"
  echo "after the assertion" >>"$LOG"
}

function test_message_that_fails_in_the_middle() {
  bashunit::fail "own message"
  echo "after the message" >>"$LOG"
}

function test_failures_that_are_handled() {
  false || true
  if false; then :; fi
  assert_same "" "$(false)"
}

function test_unset_variables_and_pipes_are_no_failures() {
  false | true
  assert_empty "$NEVER_SET"
}

function tear_down() {
  echo "tear_down" >>"$LOG"
}
