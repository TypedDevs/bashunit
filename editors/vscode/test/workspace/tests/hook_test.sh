#!/usr/bin/env bash

function set_up_before_script() {
  echo "no database" >&2
  return 1
}

function test_behind_a_failed_hook() {
  assert_same 1 1
}
