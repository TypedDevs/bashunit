#!/usr/bin/env bash

if [ "$(uname)" = "Plan 9" ]; then
  function test_on_another_system() {
    assert_same 1 1
  }
fi

function test_on_every_system() {
  assert_same 1 1
}
