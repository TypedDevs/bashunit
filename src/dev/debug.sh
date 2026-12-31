#!/usr/bin/env bash

# For debugging while you work on bashunit. The built file does not have it.
function bashunit::dump() {
  printf "[%s] %s: %s\n" "${_BASHUNIT_COLOR_SKIPPED}DUMP${_BASHUNIT_COLOR_DEFAULT}" \
    "${_BASHUNIT_COLOR_PASSED}${BASH_SOURCE[1]}:${BASH_LINENO[0]}" \
    "${_BASHUNIT_COLOR_DEFAULT}$*"
}

# Dump and Die.
function bashunit::dd() {
  printf "[%s] %s: %s\n" "${_BASHUNIT_COLOR_FAILED}DUMP${_BASHUNIT_COLOR_DEFAULT}" \
    "${_BASHUNIT_COLOR_PASSED}${BASH_SOURCE[1]}:${BASH_LINENO[0]}" \
    "${_BASHUNIT_COLOR_DEFAULT}$*"

  kill -9 $$
}
