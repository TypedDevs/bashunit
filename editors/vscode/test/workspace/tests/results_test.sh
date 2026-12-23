#!/usr/bin/env bash

function test_passes() {
  assert_same "a" "a"
}

function test_values_differ() {
  assert_same "expected value" "actual value"
}

function test_texts_differ() {
  assert_same $'one\ntwo\nthree' $'one\n2\nthree'
}

function test_is_skipped() {
  bashunit::skip "not on this system" && return
}

function test_math::adds() {
  assert_same 3 "$((1 + 2))"
}

# @data_provider provide_numbers
function test_with_rows() {
  assert_same "2" "$1"
}

function provide_numbers() {
  echo 2
  echo 3
}

function test_has_a_shell_error() {
  no_such_command_of_the_extension
}
