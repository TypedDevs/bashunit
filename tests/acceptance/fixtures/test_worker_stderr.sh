#!/usr/bin/env bash

# A data provider runs in the worker of the file, but outside of a test, so its stderr is not
# in the output of one.

function data_provider_noisy() {
  echo "WORKER-SCOPE-DIAGNOSTIC" >&2
  echo "1"
}

# @data_provider data_provider_noisy
function test_uses_a_noisy_provider() {
  assert_equals "1" "$1"
}
