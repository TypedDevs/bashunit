#!/usr/bin/env bash

# Runs a program itself, also when a test has a double with its name. With `exec` in a
# subshell, because `command` can end the shell around it on Bash 3.2.
# Arguments: $@ - the program and its arguments
function bashunit::dependencies::run() {
  (builtin exec "$@")
}

function bashunit::dependencies::has_perl() {
  command -v perl >/dev/null 2>&1
}

function bashunit::dependencies::has_powershell() {
  command -v powershell >/dev/null 2>&1
}

function bashunit::dependencies::has_bc() {
  command -v bc >/dev/null 2>&1
}

function bashunit::dependencies::has_awk() {
  command -v awk >/dev/null 2>&1
}

function bashunit::dependencies::has_git() {
  command -v git >/dev/null 2>&1
}

function bashunit::dependencies::has_curl() {
  command -v curl >/dev/null 2>&1
}

function bashunit::dependencies::has_wget() {
  command -v wget >/dev/null 2>&1
}

function bashunit::dependencies::has_python() {
  command -v python >/dev/null 2>&1
}

function bashunit::dependencies::has_node() {
  command -v node >/dev/null 2>&1
}

function bashunit::dependencies::has_tput() {
  command -v tput >/dev/null 2>&1
}
