#!/usr/bin/env bash

function test_uses_unset_variable() {
  # Passes, but fails in strict mode.
  local result="prefix_${UNDEFINED_VAR}_suffix"
  assert_same "prefix__suffix" "$result"
}
