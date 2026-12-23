#!/usr/bin/env bash

# Fixture: the hook of the file skips all tests of the file. SKIP_WITH picks the helper, and
# LOG collects what ran.

function set_up_before_script() {
  case "$SKIP_WITH" in
  skip) bashunit::skip "no docker" && return ;;
  skip_if) bashunit::skip_if true "no docker" ;;
  subshell)
    echo "docker" | while read -r _; do bashunit::skip_if true "no docker"; done
    return 0
    ;;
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
  helper) require_docker ;;
  assertion)
    assert_same "a failure" "before the skip"
    bashunit::skip_if true "no docker"
    ;;
  esac
  echo "set_up_before_script went on" >>"$LOG"
}

function require_docker() {
  bashunit::skip_unless false "no docker"
  echo "helper went on" >>"$LOG"
}

function tear_down_after_script() {
  echo "tear_down_after_script" >>"$LOG"
}

function set_up() {
  echo "set_up" >>"$LOG"
}

function tear_down() {
  echo "tear_down" >>"$LOG"
}

function provide_containers() {
  echo "provider" >>"$LOG"
  no_such_command_docker ps
}

# @data_provider provide_containers
function test_first_that_needs_docker() {
  echo "test" >>"$LOG"
  assert_same "unreachable" "reached"
}

function test_second_that_needs_docker() {
  echo "test" >>"$LOG"
  assert_same "unreachable" "reached"
}
