#!/usr/bin/env bash

function set_up() {
  DIR="$(bashunit::temp_dir)"
}

function _write_program() { # $1 = name, $2 = what it says
  printf '#!/bin/sh\necho "%s"\n' "$2" >"$DIR/$1"
  chmod +x "$DIR/$1"
}

function _has_with() { # $1 = program, $2 = PATH of the test, $3 = PATH of the run
  local PATH="$2" _BASHUNIT_DEPENDENCIES_PATH="$3"
  "bashunit::dependencies::has_$1"
}

# @data_provider provide_programs
function test_has_a_program_that_one_of_the_paths_has() {
  _write_program "$1" found

  assert_unsuccessful_code "$(_has_with "$1" /nowhere /nowhere)"
  assert_successful_code "$(_has_with "$1" "$DIR" /nowhere)"
  assert_successful_code "$(_has_with "$1" /nowhere "$DIR")"
}

function provide_programs() {
  local program
  for program in awk bc curl git node perl powershell python tput wget; do
    bashunit::data_set "$program"
  done
}

function test_a_double_does_not_stand_for_a_missing_program() {
  bashunit::mock no_such_program echo 1

  assert_unsuccessful_code "$(bashunit::dependencies::has no_such_program)"
}

function test_run_uses_the_program_behind_a_double() {
  _write_program a_program real
  bashunit::mock a_program echo double
  local PATH="$DIR:$PATH"

  assert_same real "$(bashunit::dependencies::run a_program)"
}

function test_run_prefers_the_path_that_the_run_started_with() {
  mkdir "$DIR/started_with"
  _write_program a_program "from the test"
  _write_program started_with/a_program "from the start"
  local _BASHUNIT_DEPENDENCIES_PATH="$DIR/started_with:$PATH"
  local PATH="$DIR:$PATH"

  assert_same "from the start" "$(bashunit::dependencies::run a_program)"
  assert_same "from the start" "$(bashunit::dependencies::run env a_program)"
}

function test_run_keeps_the_input_and_the_status() {
  assert_same "a b" "$(echo "a b" | bashunit::dependencies::run cat)"

  local status=0
  bashunit::dependencies::run sh -c 'exit 3' || status=$?
  assert_same 3 "$status"
}

function test_run_changes_no_path_outside() {
  local before=$PATH
  bashunit::dependencies::run cat </dev/null

  assert_same "$before" "$PATH"
}

function test_run_works_with_a_read_only_path() {
  _write_program a_program real
  local PATH="$DIR:$PATH"

  assert_same real "$(readonly PATH && bashunit::dependencies::run a_program 2>&1)"
  assert_same real "$(set -e && readonly PATH && bashunit::dependencies::run a_program 2>&1)"
}

function test_run_says_that_a_program_is_missing() {
  local output status=0
  output="$(set -e && bashunit::dependencies::run no_such_program 2>&1)" || status=$?

  assert_same 127 "$status"
  assert_contains ": no_such_program: command not found" "$output"
}

function test_has_keeps_the_places_of_programs_that_a_test_sets() {
  _write_program a_program "from hash"
  hash -p "$DIR/a_program" another_name

  assert_successful_code "$(bashunit::dependencies::has cat)"
  bashunit::dependencies::has cat
  bashunit::dependencies::has no_such_program || true

  assert_same "from hash" "$(another_name)"
}
