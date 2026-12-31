#!/usr/bin/env bash

function test_uses_nonzero_return() {
  # Passes, but fails in strict mode.
  false
  assert_same "reached" "reached"
}
