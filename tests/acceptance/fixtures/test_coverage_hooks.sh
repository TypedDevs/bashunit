#!/usr/bin/env bash

# This fixture exercises coverage attribution inside lifecycle hooks.
# The set_up hook calls src/ functions; coverage should track those lines.

function set_up() {
  local f
  f="$(bashunit::temp_file "cov-hooks")"
  if [ -n "${f:-}" ]; then
    echo "tmp created" > /dev/null
  fi
}

function test_noop() {
  assert_true true
}
