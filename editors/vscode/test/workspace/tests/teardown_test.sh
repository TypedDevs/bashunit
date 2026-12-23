#!/usr/bin/env bash

function tear_down_after_script() {
  return 3
}

function test_before_the_teardown() {
  assert_same 1 1
}
