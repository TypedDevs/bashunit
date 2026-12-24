#!/usr/bin/env bash

# Per-test context: output buffer, exit code, title, hook failure, and the per-test reset.

_BASHUNIT_TEST_OUTPUT=""
_BASHUNIT_TEST_TITLE=""
_BASHUNIT_TEST_EXIT_CODE=0
_BASHUNIT_TEST_HOOK_FAILURE=""
_BASHUNIT_TEST_HOOK_MESSAGE=""
_BASHUNIT_CURRENT_TEST_INTERPOLATED_NAME=""
_BASHUNIT_ASSERTION_FAILED_IN_TEST=0


# The values of the data provider row that runs, as " ('1', '2')". They belong to the
# title of the test, which does not say them itself.
_BASHUNIT_TEST_ROW=""

# Arguments: $@ - the values, none for a test without a row
function bashunit::state::set_test_row() {
  _BASHUNIT_TEST_ROW=""
  [ "$#" -gt 0 ] || return 0
  local value line text values=""
  for value in "$@"; do
    # On Bash 3, the search for the line end takes seconds in a long text.
    line=${value:0:400}
    line=${line%%$'\n'*}
    bashunit::str::cut_to_slot "$line" 40
    text=$_BASHUNIT_STR_CUT_OUT
    if [ "$line" != "$value" ] && [ "$text" = "$line" ]; then
      case "$text" in
      *$'\033'*)
        bashunit::str::strip_ansi_to_slot "$text"
        text=$_BASHUNIT_STR_STRIPPED_OUT
        ;;
      esac
      # Without the braces, Bash 3 takes the first byte of "…" for a part of the name.
      text="${text}…"
    fi
    values="$values, '$text'"
  done
  _BASHUNIT_TEST_ROW=" (${values#, })"
}

# Records a result that was printed. The separator tells its type from the same word
# in the text of a failure.
# Arguments: $1 - type, $2 - text
function bashunit::state::add_test_output() {
  _BASHUNIT_TEST_OUTPUT="$_BASHUNIT_TEST_OUTPUT"$'\x1e'"[$1]$2"
  if [ "$BASH_SUBSHELL" != "$_BASHUNIT_STATE_SUBSHELL_DEPTH" ]; then
    bashunit::state::leave_in_subshell line "${_BASHUNIT_TEST_FAILURE_LINE:-}"
    bashunit::state::leave_text_in_subshell output $'\x1e'"[$1]$2"
  fi
}

_BASHUNIT_STATE_FAILURES_OUT=""

# Writes the failures among the recorded results into the slot, one below the other.
# Arguments: $1 - what add_test_output recorded
function bashunit::state::failures_to_slot() {
  local rest=$1 result failures=""
  while :; do
    case "$rest" in *$'\x1e['*) ;; *) break ;; esac
    rest=${rest#*$'\x1e['}
    result=${rest%%$'\x1e['*}
    case "$result" in fail*) failures=${failures:+$failures$'\n'}${result#*]} ;; esac
  done
  _BASHUNIT_STATE_FAILURES_OUT=$failures
}

_BASHUNIT_STATE_PLAIN_OUTPUT_OUT=""

# Writes the recorded results into the slot without their types, each on a line of
# its own.
# Arguments: $1 - what add_test_output recorded
function bashunit::state::plain_output_to_slot() {
  [ "$_BASHUNIT_BASH_READ_JOINS_LINES" = false ] || local LC_ALL=C
  local text=${1#$'\x1e['*]} line next count=0 lines
  lines=()
  # Line by line, because on Bash 3 replacing in a long text takes minutes.
  while IFS= read -r line; do
    while :; do
      case "$line" in
      *$'\x1e['*']'*)
        next=${line#*$'\x1e['}
        line=${line%%$'\x1e['*}$'\n'${next#*]}
        ;;
      *) break ;;
      esac
    done
    lines[count]=$line
    count=$((count + 1))
  done <<EOF
$text
EOF
  local IFS=$'\n'
  _BASHUNIT_STATE_PLAIN_OUTPUT_OUT="${lines[*]}"
}


function bashunit::state::set_test_exit_code() {
  _BASHUNIT_TEST_EXIT_CODE="$1"
}


function bashunit::state::set_test_title() {
  _BASHUNIT_TEST_TITLE="$1"
}


function bashunit::state::reset_test_title() {
  _BASHUNIT_TEST_TITLE=""
}


function bashunit::state::set_current_test_interpolated_function_name() {
  _BASHUNIT_CURRENT_TEST_INTERPOLATED_NAME="$1"
}


function bashunit::state::reset_current_test_interpolated_function_name() {
  _BASHUNIT_CURRENT_TEST_INTERPOLATED_NAME=""
}


function bashunit::state::set_test_hook_failure() {
  _BASHUNIT_TEST_HOOK_FAILURE="$1"
}


function bashunit::state::set_test_hook_message() {
  _BASHUNIT_TEST_HOOK_MESSAGE="$1"
}


function bashunit::state::mark_assertion_failed_in_test() {
  _BASHUNIT_ASSERTION_FAILED_IN_TEST=1
}


function bashunit::state::initialize_assertions_count() {
  _BASHUNIT_ASSERTIONS_PASSED=0
  _BASHUNIT_ASSERTIONS_FAILED=0
  _BASHUNIT_ASSERTIONS_SKIPPED=0
  _BASHUNIT_ASSERTIONS_INCOMPLETE=0
  _BASHUNIT_ASSERTIONS_SNAPSHOT=0
  _BASHUNIT_TEST_OUTPUT=""
  _BASHUNIT_TEST_TITLE=""
  _BASHUNIT_TEST_HOOK_FAILURE=""
  _BASHUNIT_TEST_HOOK_MESSAGE=""
  _BASHUNIT_ASSERTION_FAILED_IN_TEST=0
  bashunit::assert::once_reset
}
