#!/usr/bin/env bash

# Programs of bashunit come from here first. A test can change PATH, and a sandbox does.
_BASHUNIT_DEPENDENCIES_PATH=$PATH

# Runs a program itself, also when a test has a double with its name, or a stub in PATH.
# With `exec` in a subshell, because `command` can end the shell around it on Bash 3.2.
# Arguments: $@ - the program and its arguments
# shellcheck disable=SC2030,SC2031 # The change of PATH ends with the subshell, on purpose.
function bashunit::dependencies::run() {
  (
    PATH="$_BASHUNIT_DEPENDENCIES_PATH${PATH:+:$PATH}"
    builtin exec "$@"
  )
}

# Returns 0 when there is such a program. A double of it is none.
# Arguments: $1 - its name
# shellcheck disable=SC2031
function bashunit::dependencies::has() {
  local PATH="$_BASHUNIT_DEPENDENCIES_PATH${PATH:+:$PATH}"
  builtin type -P "$1" >/dev/null 2>&1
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
