#!/usr/bin/env bash

# Programs of bashunit come from here first. A test can change PATH, and a sandbox does.
_BASHUNIT_DEPENDENCIES_PATH=$PATH

# Call it after code that sets PATH for the whole run, such as a bootstrap file.
function bashunit::dependencies::remember_path() {
  _BASHUNIT_DEPENDENCIES_PATH=$PATH
}

# Runs a program itself, also when a test has a double with its name, or a stub in PATH.
# With `exec` in a subshell, because `command` can end the shell around it on Bash 3.2.
# Arguments: $@ - the program and its arguments
# Returns the status of the program, 127 when there is none. On Bash 3.2, it is 1 when the
# environment is too large to start one.
# shellcheck disable=SC2030,SC2031 # The change of PATH ends with the subshell, on purpose.
function bashunit::dependencies::run() {
  (
    # A test can make PATH read-only.
    local PATH="$_BASHUNIT_DEPENDENCIES_PATH${PATH:+:$PATH}" 2>/dev/null || true
    # The runner knows this text for a missing command, but not the one of exec.
    builtin type -P "$1" >/dev/null || {
      builtin printf '%s: line %s: %s: command not found\n' "${BASH_SOURCE[0]}" "$LINENO" "$1" >&2
      builtin exit 127
    }
    builtin exec "$@"
  )
}

# Returns 0 when there is such a program. A double of it is none.
# Arguments: $1 - its name
# shellcheck disable=SC2030,SC2031
function bashunit::dependencies::has() {
  builtin type -P "$1" >/dev/null 2>&1 || (
    # In a subshell, because a new PATH makes Bash forget the places set with `hash -p`.
    local PATH="$_BASHUNIT_DEPENDENCIES_PATH" || true
    builtin type -P "$1"
  ) >/dev/null 2>&1
}

function bashunit::dependencies::has_perl() {
  bashunit::dependencies::has perl
}

function bashunit::dependencies::has_powershell() {
  bashunit::dependencies::has powershell
}

function bashunit::dependencies::has_bc() {
  bashunit::dependencies::has bc
}

function bashunit::dependencies::has_awk() {
  bashunit::dependencies::has awk
}

function bashunit::dependencies::has_git() {
  bashunit::dependencies::has git
}

function bashunit::dependencies::has_curl() {
  bashunit::dependencies::has curl
}

function bashunit::dependencies::has_wget() {
  bashunit::dependencies::has wget
}

function bashunit::dependencies::has_python() {
  bashunit::dependencies::has python
}

function bashunit::dependencies::has_node() {
  bashunit::dependencies::has node
}

function bashunit::dependencies::has_tput() {
  bashunit::dependencies::has tput
}
