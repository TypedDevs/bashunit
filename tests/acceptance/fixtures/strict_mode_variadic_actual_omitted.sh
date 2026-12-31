#!/usr/bin/env bash

# The last operand of these assertions is "${@:2}". Without it, that is an empty array, which is
# an unbound variable under `set -u` before Bash 4.4.
function test_contains_without_actual() {
  assert_contains "needle"
}

function test_string_starts_with_without_actual() {
  assert_string_starts_with "prefix"
}
