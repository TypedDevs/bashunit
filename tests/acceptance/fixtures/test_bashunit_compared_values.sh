#!/usr/bin/env bash

# Fixture: failures with and without two values to compare. $SNAPSHOT is a file with "old text".

function test_values_with_special_characters() {
  assert_same $'a "quoted"\ttext\n' 'a\b'
}

function test_values_behind_captured_failures() {
  assert_assertion_fails assert_same "captured" "ignored"
  : "$(assert_same "captured" "ignored")"
  assert_same "first" "actual"
  assert_same "second" "not run"
}

function test_values_in_a_subshell() {
  (assert_same "inner" "")
}

function test_values_of_a_snapshot() {
  assert_match_snapshot "new text" "$SNAPSHOT"
}

function test_values_are_no_comparison() {
  assert_contains "x" "abc"
}

function test_values_are_the_same() {
  assert_same 1 1
}
