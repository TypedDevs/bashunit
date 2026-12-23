#!/usr/bin/env bash

function test_that_takes_long() {
  sleep 60 &
  echo $! >"$SLOW_TEST_FOLDER/pid"
  wait
}

function tear_down_after_script() {
  touch "$SLOW_TEST_FOLDER/teardown"
}
