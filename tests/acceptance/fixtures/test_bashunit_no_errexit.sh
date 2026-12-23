#!/usr/bin/env bash

# Fixture: the same without the line for errexit.

function test_command_that_fails_without_errexit() {
  false
  assert_same 1 1
}
