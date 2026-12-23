#!/usr/bin/env bash

# Fixture: a hook skips the test that runs. SKIP_WITH picks the helper, and LOG collects
# what ran.

function set_up() {
  case "$SKIP_WITH" in
  skip) bashunit::skip "no docker" && return ;;
  skip_if) bashunit::skip_if true "no docker" ;;
  subshell) echo "docker" | while read -r _; do bashunit::skip_if true "no docker"; done ;;
  failure)
    bashunit::skip "no docker"
    false
    ;;
  errexit)
    set -euo pipefail
    bashunit::skip_if true "no docker"
    ;;
  not_met)
    bashunit::skip_if "[ 1 -eq 2 ]" "no docker"
    bashunit::skip_unless true "no docker"
    ;;
  esac
  echo "set_up went on" >>"$LOG"
}

function tear_down() {
  echo "tear_down" >>"$LOG"
}

function test_that_needs_docker() {
  echo "test" >>"$LOG"
  assert_same "unreachable" "reached"
}
