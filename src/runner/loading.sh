#!/usr/bin/env bash

# What goes wrong while a test file or a benchmark loads, outside of its functions.

# The first error that the file did not handle.
_BASHUNIT_RUNNER_LOAD_ERROR=""

# The ERR trap while a test file loads. An error of the shell, such as a sourced file that
# is missing, does not stop the shell, and then the tests fail for reasons that seem to be
# others. Bash does not call it for an error that the file handles: `nproc || echo 2`.
# Arguments: $1 - the status of the command that failed, $2 - its file, $3 - its line
function bashunit::runner::note_load_error() {
  if [ "$_BASHUNIT_ENV_FILE_CODE" != loading ] || [ -n "$_BASHUNIT_RUNNER_LOAD_ERROR" ] ||
    [ ! -s "$_BASHUNIT_ENV_FILE_CODE_OUTPUT" ]; then
    return 0
  fi
  bashunit::runner::last_error_to_slot "$(<"$_BASHUNIT_ENV_FILE_CODE_OUTPUT")"
  local error=$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT
  if [ -z "$error" ] || bashunit::runner::_is_readonly_error "$error"; then
    return 0
  fi
  # Another command can fail behind an error that the file handled, as `read` does at the
  # end of its input. The error of this one names its place, unless it is in a function.
  local number=${error#"${error%%[0-9]*}"}
  number=${number%%[!0-9]*}
  case "$1 $_BASHUNIT_RUNNER_ERROR_LINE_OUT" in
  "126 "* | "127 "*) ;;
  *" $2: "*) [ "$number" = "$3" ] || bashunit::runner::_is_syntax_error "$error" || return 0 ;;
  *) bashunit::runner::_is_syntax_error "$error" || return 0 ;;
  esac
  _BASHUNIT_RUNNER_LOAD_ERROR=$error
}

_BASHUNIT_RUNNER_SOURCE_STATUS_OUT=0

# Arguments: $1 - the status that sourcing the file ended with,
#            $2 - the file that took its stderr
function bashunit::runner::finish_loading_file() {
  _BASHUNIT_RUNNER_SOURCE_STATUS_OUT=$1
  bashunit::env::leave_file_code
  if bashunit::env::file_code_failed_an_assertion; then
    _BASHUNIT_RUNNER_SOURCE_STATUS_OUT=1
    bashunit::state::failures_to_slot "$_BASHUNIT_TEST_OUTPUT"
    printf '%s\n' "An assertion outside its functions failed." "$_BASHUNIT_STATE_FAILURES_OUT" >>"$2"
  elif [ "$1" -eq 0 ] && [ -s "$2" ]; then
    bashunit::runner::drop_readonly_errors_to_slot "$(<"$2")" "$_BASHUNIT_ENV_FILE_CODE_FILE"
    local printed=$_BASHUNIT_RUNNER_LOAD_OUTPUT_OUT
    # A syntax error ends the file, and on Bash 3 its status can still be 0.
    bashunit::runner::last_error_to_slot "$printed"
    if [ -n "$_BASHUNIT_RUNNER_LOAD_ERROR" ] || bashunit::runner::has_usage_error "$printed" ||
      bashunit::runner::_is_syntax_error "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT"; then
      _BASHUNIT_RUNNER_SOURCE_STATUS_OUT=1
    elif [ -n "$printed" ]; then
      printf '%s\n' "$printed" >&2
    fi
  fi
  # stdout holds nothing but the list.
  if bashunit::env::is_list_enabled && [ -s "$_BASHUNIT_RUNNER_SOURCE_OUT_FILE_OUT" ]; then
    "$CAT" "$_BASHUNIT_RUNNER_SOURCE_OUT_FILE_OUT" >&2
  fi
}

_BASHUNIT_RUNNER_LOAD_OUTPUT_OUT=""

# Writes an output into the slot, without the errors about constants of a library. All test
# files load into one shell, so when two of them source the same one, the second time is
# refused, and nothing is wrong. A constant of the test file itself can have another value.
# Arguments: $1 - the output, $2 - the test file
function bashunit::runner::drop_readonly_errors_to_slot() {
  _BASHUNIT_RUNNER_LOAD_OUTPUT_OUT=$1
  bashunit::runner::_is_readonly_error "$1" || return 0

  local line lines
  lines=()
  while IFS= read -r line; do
    if bashunit::runner::_is_readonly_error "$line" && bashunit::runner::has_shell_error_prefix "$line"; then
      case "$line" in "$2: "*) ;; *) continue ;; esac
    fi
    lines[${#lines[@]}]=$line
  done <<EOF
$1
EOF
  local IFS=$'\n'
  _BASHUNIT_RUNNER_LOAD_OUTPUT_OUT="${lines[*]-}"
}

# The ERR trap that the current file asked to extend into functions, as `trap -p`
# prints it. Empty for almost every file.
_BASHUNIT_RUNNER_FILE_ERR_TRAP=""

# With errtrace on, that trap would fire on the runner's own commands too.
# execute_test_body sets it again for the test.
function bashunit::runner::keep_file_err_trap() {
  _BASHUNIT_RUNNER_FILE_ERR_TRAP=""
  case "$-" in *E*) _BASHUNIT_RUNNER_FILE_ERR_TRAP=$(trap -p ERR) ;; esac
  case "$_BASHUNIT_RUNNER_FILE_ERR_TRAP" in
  *bashunit::runner::note_load_error*) _BASHUNIT_RUNNER_FILE_ERR_TRAP="" ;;
  esac
}
