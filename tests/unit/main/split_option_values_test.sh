#!/usr/bin/env bash
set -euo pipefail

function _split() {
  bashunit::main::split_option_values "$@"
  printf '[%s]' "${_BASHUNIT_MAIN_ARGUMENTS_OUT[@]+"${_BASHUNIT_MAIN_ARGUMENTS_OUT[@]}"}"
}

# @data_provider provide_arguments
function test_an_option_can_have_its_value_behind_an_equals_sign() {
  local expected=$1
  shift

  assert_same "$expected" "$(_split "$@")"
}

function provide_arguments() {
  bashunit::data_set "[--filter][login]" --filter=login
  bashunit::data_set "[tests][--jobs][2][--simple]" tests --jobs=2 --simple
  bashunit::data_set "[--filter][a=b c]" "--filter=a=b c"
  bashunit::data_set "[--filter][]" --filter=
  bashunit::data_set "[--filter][--tag=x]" --filter --tag=x
  # The parser takes an optional value as it is. Split, the value or the argument behind
  # it could be taken for the other one.
  bashunit::data_set "[--changed=main][tests]" --changed=main tests
  bashunit::data_set "[--coverage-report-html=][tests]" --coverage-report-html= tests
  bashunit::data_set "[--parallel=2]" --parallel=2
  bashunit::data_set "[--unknown=2]" --unknown=2
  bashunit::data_set "[x=1_test.sh]" x=1_test.sh
  bashunit::data_set "[--assert][equals][--filter=x][--filter=x]" --assert equals --filter=x --filter=x
  bashunit::data_set "[--assert][equals][--filter=x]" --assert=equals --filter=x
  bashunit::data_set "[]"
}

# The help shows `--name <value>`.
# @data_provider provide_subcommands
function test_every_option_with_a_value_in_the_help_can_have_it_behind_an_equals_sign() {
  local option options missing=""
  options="$("bashunit::console_header::print_$1_help" |
    sed -n 's/^  *\(-[-a-zA-Z, ]*\) <.*/\1/p' | tr ',' '\n' | tr -d ' ' | grep '^--' | sort -u)"

  for option in $options; do
    [ "$(_split "$option=value")" = "[$option][value]" ] || missing="$missing $option"
  done

  assert_not_empty "$options"
  assert_empty "$missing"
}

# @data_provider provide_optional_values
function test_an_optional_value_can_be_left_out() {
  local expected=$1
  shift

  bashunit::main::optional_value_to_slot "$@"

  assert_same "$expected" "$_BASHUNIT_MAIN_OPTION_VALUE_OUT, $_BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT"
}

function provide_optional_values() {
  bashunit::data_set "main, 1" --changed=main tests
  bashunit::data_set ", 1" --changed= tests
  bashunit::data_set "a=b, 1" --changed=a=b
  bashunit::data_set "main, 2" --changed main
  bashunit::data_set ", 1" --changed --simple
  bashunit::data_set ", 1" --changed ""
  bashunit::data_set ", 1" --changed
}

function provide_subcommands() {
  bashunit::data_set test
  bashunit::data_set bench
}
