#!/usr/bin/env bash

# Resolving and normalising test-function and variable names.


_BASHUNIT_HELPER_TESTFN_OUT=""

# Walks up the call stack to the first function that looks like a test, which starts with
# "test_" or "test" (camelCase). Without one, as in a hook, it is the first function behind
# the caller that is not part of bashunit.
function bashunit::helper::find_test_function_name_to_slot() {
  local i
  for ((i = 0; i < ${#FUNCNAME[@]}; i++)); do
    _BASHUNIT_HELPER_TESTFN_OUT=${FUNCNAME[$i]}
    case "$_BASHUNIT_HELPER_TESTFN_OUT" in
    test_* | test[A-Z]*) return ;;
    esac
  done
  for ((i = 2; i < ${#FUNCNAME[@]}; i++)); do
    _BASHUNIT_HELPER_TESTFN_OUT=${FUNCNAME[$i]}
    case "$_BASHUNIT_HELPER_TESTFN_OUT" in
    bashunit::*) ;;
    *) return ;;
    esac
  done
  _BASHUNIT_HELPER_TESTFN_OUT=""
}

_BASHUNIT_HELPER_NORMALIZED_OUT=""


# Writes the title of a test into the slot: "test_some_logic" is "Some logic".
# Arguments: $1 - function name, $2 - its interpolated name (optional)
function bashunit::helper::normalize_test_function_name_to_slot() {
  local original_fn_name="${1-}"
  local interpolated_fn_name="${2-}"

  # Not through the accessors, which would fork for each test.
  local custom_title="$_BASHUNIT_TEST_TITLE"
  if [ -n "$custom_title" ]; then
    _BASHUNIT_HELPER_NORMALIZED_OUT=$custom_title
    return
  fi

  if [ -z "$interpolated_fn_name" ]; then
    case "${original_fn_name}" in
    *"::"*)
      local state_interpolated_fn_name="$_BASHUNIT_CURRENT_TEST_INTERPOLATED_NAME"

      if [ -n "$state_interpolated_fn_name" ]; then
        interpolated_fn_name="$state_interpolated_fn_name"
      fi
      ;;
    esac
  fi

  if [ -n "$interpolated_fn_name" ]; then
    original_fn_name="$interpolated_fn_name"
  fi

  local result

  result="${original_fn_name#test_}"
  # "testFoo"
  if [ "$result" = "$original_fn_name" ]; then
    result="${original_fn_name#test}"
  fi
  result="${result//_/ }"
  # `${result^}` needs Bash 4.
  local first_char="${result:0:1}"
  case "$first_char" in
  a) first_char='A' ;; b) first_char='B' ;; c) first_char='C' ;; d) first_char='D' ;;
  e) first_char='E' ;; f) first_char='F' ;; g) first_char='G' ;; h) first_char='H' ;;
  i) first_char='I' ;; j) first_char='J' ;; k) first_char='K' ;; l) first_char='L' ;;
  m) first_char='M' ;; n) first_char='N' ;; o) first_char='O' ;; p) first_char='P' ;;
  q) first_char='Q' ;; r) first_char='R' ;; s) first_char='S' ;; t) first_char='T' ;;
  u) first_char='U' ;; v) first_char='V' ;; w) first_char='W' ;; x) first_char='X' ;;
  y) first_char='Y' ;; z) first_char='Z' ;;
  esac
  result="${first_char}${result:1}"

  _BASHUNIT_HELPER_NORMALIZED_OUT=$result
}


# Prints what normalize_test_function_name_to_slot writes.
function bashunit::helper::normalize_test_function_name() {
  bashunit::helper::normalize_test_function_name_to_slot "${1-}" "${2-}"
  echo "$_BASHUNIT_HELPER_NORMALIZED_OUT"
}


function bashunit::helper::escape_single_quotes() {
  local value="$1"
  # shellcheck disable=SC1003
  echo "${value//\'/'\'\\''\'}"
}


function bashunit::helper::interpolate_function_name() {
  local function_name="$1"
  shift

  # Placeholders look like "::N::", so a name without "::" can never interpolate.
  # Short-circuit to skip the per-arg escape_single_quotes forks in that case.
  case "$function_name" in
  *::*) ;;
  *)
    echo "$function_name"
    return
    ;;
  esac

  local -a args
  local args_count=$#
  args=("$@")
  local result="$function_name"

  local i
  for ((i = 0; i < args_count; i++)); do
    local placeholder="::$((i + 1))::"
    # shellcheck disable=SC2155
    local value="$(bashunit::helper::escape_single_quotes "${args[$i]}")"
    value="'$value'"
    result="${result//${placeholder}/${value}}"
  done

  echo "$result"
}


_BASHUNIT_HELPER_VARNAME_OUT=""

# What the name of a variable can have. Spelled out, because a range such as a-z also has
# an ñ in some languages.
_BASHUNIT_HELPER_LETTERS=abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_
_BASHUNIT_HELPER_NAME_CHARACTERS=${_BASHUNIT_HELPER_LETTERS}0123456789

# Turns a text into the name of a variable, into _BASHUNIT_HELPER_VARNAME_OUT.
function bashunit::helper::normalize_variable_name_to_slot() {
  local input_string="$1"
  local normalized_string="${input_string//[!$_BASHUNIT_HELPER_NAME_CHARACTERS]/_}"

  # The first character must be a letter or an underscore. An empty text becomes `_`.
  case "${normalized_string:0:1}" in
  [$_BASHUNIT_HELPER_LETTERS]) ;;
  *) normalized_string="_$normalized_string" ;;
  esac

  _BASHUNIT_HELPER_VARNAME_OUT=$normalized_string
}


_BASHUNIT_HELPER_TEST_ID_OUT=""
function bashunit::helper::test_id_to_slot() {
  local id_function="$2"
  id_function="${id_function//[%]/%25}"
  id_function="${id_function//:/%3A}"
  _BASHUNIT_HELPER_TEST_ID_OUT="$1::$id_function"
}
