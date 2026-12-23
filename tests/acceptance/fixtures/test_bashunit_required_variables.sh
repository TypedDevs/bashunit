#!/usr/bin/env bash

# Fixture: "${name:?}" ends a test and fails it, and `exit 0` ends one without a failure.

function test_required_value() {
  assert_same 1 1
  echo "${NEVER_SET:?}"
  assert_same "unreachable" "reached"
}

function test_required_value_with_a_message() {
  local folder
  assert_same 1 1
  folder="${NEVER_SET:?this folder is needed}/file"
  assert_same "unreachable" "$folder"
}

function test_required_value_in_a_function() {
  write_to_folder() { echo "text" >"${NEVER_SET:?}/file"; }
  assert_same 1 1
  write_to_folder
}

function test_exit_with_zero() {
  assert_same 1 1
  exit 0
}

function test_exit_with_zero_in_a_function() {
  finish() { "$@"; }
  assert_same 1 1
  finish exit 0
}
