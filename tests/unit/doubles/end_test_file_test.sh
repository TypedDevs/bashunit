#!/usr/bin/env bash
# shellcheck disable=SC2329

# The runner calls this at the end of each test file.

function test_the_doubles_of_a_bootstrap_file_are_made_again_without_a_search() {
  local log
  log="$(bashunit::temp_file)"
  function greet() { echo "hello"; }
  bashunit::mock greet echo "bootstrap"
  bashunit::doubles::remember_bootstrap
  # It reads the list of all functions, which takes long after each of many files.
  function bashunit::doubles::save_original() { echo "$1" >>"$log"; }

  bashunit::doubles::end_test_file
  bashunit::doubles::end_test_file

  assert_same "bootstrap" "$(greet)"
  assert_file_empty_or_missing "$log"
  bashunit::unmock greet
  assert_same "hello" "$(greet)"
}

function assert_file_empty_or_missing() {
  assert_same "" "$(cat "$1")"
}

# Bash 3.2 cannot read what it prints for a here-document in front of a pipe.
function test_a_function_that_cannot_come_back_is_named() {
  local errors
  errors="$(bashunit::temp_file)"
  function shout() { echo "hello"; }
  bashunit::mock shout echo "double"
  _BASHUNIT_DOUBLE_shout_ORIGINAL='shout () { echo | | }'

  bashunit::doubles::end_test_file 2>"$errors"

  assert_same "bashunit: the function 'shout' is gone, Bash $BASH_VERSION cannot read it again after its double" \
    "$(cat "$errors")"
}

# A run that a test starts would take them for its own.
function test_what_a_double_has_replaced_stays_in_this_shell() {
  function greet() { echo "hello"; }
  bashunit::mock greet echo "double"

  assert_not_contains "_BASHUNIT_DOUBLE_" "$(env)"
}
