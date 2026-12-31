#!/usr/bin/env bash

# Fixture: nothing runs behind the command that fails in set_up.

function set_up() {
  false
  touch "$SETUP_MARKER_FILE"
}

function test_dummy() {
  assert_same "foo" "foo"
}
