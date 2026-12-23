#!/usr/bin/env bash

# Fixture: a spy or snapshot assertion that fails, or that comes after a failure.

function set_up() {
  bashunit::spy touch
}

function test_spy_comes_first() {
  assert_have_been_called touch
  assert_same "second" "reached"
}

function test_spy_comes_second() {
  assert_same "first" "fails"
  assert_have_been_called touch
}

function test_each_spy_assertion_comes_second() {
  assert_same "first" "fails"
  assert_have_been_called_with touch "a"
  assert_have_been_called_with_args touch "a"
  assert_have_been_called_with_any touch "a"
  assert_have_been_called_times 2 touch
  assert_have_been_called_nth_with 1 touch "a"
  assert_not_called touch
  assert_have_never_been_called touch
}

function test_missing_snapshot_comes_second() {
  assert_same "first" "fails"
  assert_match_named_snapshot "never recorded" "text"
}

function test_missing_snapshot_comes_first() {
  BASHUNIT_SNAPSHOT_CREATE=false assert_match_named_snapshot "never recorded" "text"
  assert_same "second" "reached"
}

function test_different_snapshot_comes_first() {
  assert_match_snapshot_of_the_test "text"
  assert_same "second" "reached"
}

function test_spies_of_one_assertion() {
  assert_was_touched
}

function test_spy_in_a_helper() {
  check_touch
}

function check_touch() {
  assert_have_been_called touch
}

function assert_was_touched() {
  bashunit::assert_once "a touched file"
  assert_have_been_called touch
  assert_have_been_called_times 1 touch
}

function assert_match_snapshot_of_the_test() {
  assert_match_snapshot "$1" "$SNAPSHOT_FILE"
}
