#!/usr/bin/env bash

# Fixture: with --strict, each of these ends the test and fails it, also without a message.

function test_source_of_a_missing_file() {
  assert_same 1 1
  source ./no_such_file.sh 2>/dev/null
  assert_same "unreachable" "reached"
}

function test_source_of_a_broken_file() {
  local file
  file="$(bashunit::temp_file)"
  echo 'if then' >"$file"
  assert_same 1 1
  # shellcheck source=/dev/null
  . "$file" 2>/dev/null
  assert_same "unreachable" "reached"
}

function test_eval_of_broken_code() {
  assert_same 1 1
  eval 'echo | |' 2>/dev/null
  assert_same "unreachable" "reached"
}

function test_exit_with_zero_in_a_file() {
  local file
  file="$(bashunit::temp_file)"
  echo 'exit 0' >"$file"
  assert_same 1 1
  # shellcheck source=/dev/null
  source "$file"
}

function test_exit_with_zero_in_an_eval() {
  assert_same 1 1
  eval 'exit 0'
}
