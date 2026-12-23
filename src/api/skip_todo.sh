#!/usr/bin/env bash

# Whether a skip has ended a hook of the file, which then returns the status of a failure.
_BASHUNIT_HOOK_ENDED_BY_SKIP=false

##
# Marks the running test skipped, whichever hook or helper function asks for it.
# In a hook of the file there is no test to show yet.
# Arguments: $1 - reason (optional)
##
function bashunit::skip::__mark() {
  if [ -n "$_BASHUNIT_HOOK_DEPTH" ]; then
    bashunit::state::add_assertions_skipped "${1-}"
    return
  fi

  bashunit::helper::normalize_test_function_name_to_slot "${_BASHUNIT_TEST_LOCATION_FN:-}"
  bashunit::skip::__mark_with_label "$_BASHUNIT_HELPER_NORMALIZED_OUT" "${1-}"
}

##
# Marks the running test skipped under an explicit label, for callers that know
# the test function without standing on its stack -- the `# @skip` annotation
# is applied by the runner itself.
# Arguments: $1 - label, $2 - reason (optional)
##
function bashunit::skip::__mark_with_label() {
  bashunit::console_results::print_skipped_test "${1}" "${2-}"

  bashunit::state::add_assertions_skipped "${2-}"
}

##
# Marks the test or the hook skipped and ends it.
#
# A Bash 3.0 function cannot return on its caller's behalf, but the test body
# runs inside the capture subshell (bashunit::runner::execute_test_body), and
# end_test writes the assertion counters and the captured output before it exits.
# This is what `bashunit::skip && return` did by hand at every call site.
#
# Called from inside a test's own `$(...)`, it ends that subshell only, as any
# exit would.
# Arguments: $1 - reason (optional)
##
function bashunit::skip::__mark_and_stop() {
  bashunit::skip::__mark "${1-}"
  if [ "$BASH_SUBSHELL" = "$_BASHUNIT_HOOK_DEPTH" ]; then
    # A hook of the file runs in the shell of the run, so it must return. This status makes
    # each function up to the hook return in turn, and must not end the shell.
    _BASHUNIT_HOOK_ENDED_BY_SKIP=true
    trap '[ "${FUNCNAME[0]:-}" = bashunit::runner::execute_file_hook ] || return 1' ERR
    set +e
    return 1
  fi
  bashunit::runner::end_test 0
}

function bashunit::skip() {
  bashunit::skip::__mark "${1-}"
}

# Runs a condition as a shell command. The "if" belongs inside: Bash 3 takes a condition that
# fails in an eval for an error of the hook around it.
function bashunit::skip::__holds() {
  eval "if $1
  then return 0; fi"
  return 1
}

##
# Skips the test when the condition succeeds. The condition is evaluated as a
# shell command, so it can carry arguments:
#
#   bashunit::skip_if "[ -n \"${CI:-}\" ]" "flaky on CI"
#
# Arguments: $1 - condition, $2 - reason (optional)
##
function bashunit::skip_if() {
  if bashunit::skip::__holds "${1-}"; then
    bashunit::skip::__mark_and_stop "${2-}"
  fi
}

##
# Skips the test unless the condition succeeds; the mirror of skip_if.
# Arguments: $1 - condition, $2 - reason (optional)
##
function bashunit::skip_unless() {
  if bashunit::skip::__holds "${1-}"; then
    return 0
  fi

  bashunit::skip::__mark_and_stop "${2-}"
}

##
# Skips the test unless every given command resolves, naming the first one
# missing as the reason.
# Arguments: $@ - commands
##
function bashunit::skip_unless_command() {
  local cmd
  for cmd in "$@"; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
      bashunit::skip::__mark_and_stop "requires $cmd"
    fi
  done
}

##
# Skips the test on the given operating system: windows, macos or linux.
# An unrecognised name is a usage error, reported through the Error channel,
# rather than a test that silently never skips.
# Arguments: $1 - os, $2 - reason (optional)
##
function bashunit::skip_on() {
  local os=${1-}
  local reason=${2-}
  local matches=false

  case "$os" in
  windows)
    if bashunit::check_os::is_windows; then
      matches=true
    fi
    ;;
  macos)
    if bashunit::check_os::is_macos; then
      matches=true
    fi
    ;;
  linux)
    if bashunit::check_os::is_linux; then
      matches=true
    fi
    ;;
  *)
    # Same machine-detectable channel as an assertion misuse, so the runner
    # reports it as an Error instead of letting a typo pass for a green test.
    bashunit::assert::usage_error_detail "bashunit::skip_on" \
      "accepts windows, macos or linux, got '$os'"
    return 1
    ;;
  esac

  if [ "$matches" = true ]; then
    bashunit::skip::__mark_and_stop "$reason"
  fi
}

function bashunit::todo() {
  local pending=${1-}
  bashunit::helper::normalize_test_function_name_to_slot "${_BASHUNIT_TEST_LOCATION_FN:-}"

  bashunit::console_results::print_incomplete_test "$_BASHUNIT_HELPER_NORMALIZED_OUT" "${pending}"

  bashunit::state::add_assertions_incomplete "${pending}"
}
