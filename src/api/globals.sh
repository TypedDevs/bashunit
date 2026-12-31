#!/usr/bin/env bash

# This file provides a set of global functions to developers.

function bashunit::current_dir() {
  bashunit::dependencies::run dirname "${BASH_SOURCE[1]}"
}

function bashunit::current_filename() {
  bashunit::dependencies::run basename "${BASH_SOURCE[1]}"
}

function bashunit::caller_filename() {
  bashunit::dependencies::run dirname "${BASH_SOURCE[2]}"
}

function bashunit::caller_line() {
  echo "${BASH_LINENO[1]}"
}

function bashunit::is_command_available() {
  command -v "$1" >/dev/null 2>&1
}

_BASHUNIT_TEMP_PREFIX_OUT=""

##
# Writes the "<id>_" prefix of the test that owns a new temporary file into the slot, or
# that of the script, as in set_up_before_script. Records that the owner created something
# under BASHUNIT_TEMP_DIR, so the cleanup can decide without reading the directory. A
# redirect, not a fork. Without an owner there is no prefix and nothing to record: the
# cleanup never looks for such a file.
##
function bashunit::_temp_prefix_to_slot() {
  local owner=${BASHUNIT_CURRENT_TEST_ID:-${BASHUNIT_CURRENT_SCRIPT_ID:-}}
  _BASHUNIT_TEMP_PREFIX_OUT=""
  [ -n "$owner" ] || return 0
  _BASHUNIT_TEMP_PREFIX_OUT="${owner}_"
  : >"$BASHUNIT_TEMP_DIR/${owner}_.mark" 2>/dev/null || true
}

function bashunit::temp_file() {
  bashunit::_temp_prefix_to_slot
  "$MKTEMP" "$BASHUNIT_TEMP_DIR/$_BASHUNIT_TEMP_PREFIX_OUT${1:-bashunit}.XXXXXXX"
}

function bashunit::temp_dir() {
  bashunit::_temp_prefix_to_slot
  "$MKTEMP" -d "$BASHUNIT_TEMP_DIR/$_BASHUNIT_TEMP_PREFIX_OUT${1:-bashunit}.XXXXXXX"
}

function bashunit::cleanup_testcase_temp_files() {
  bashunit::internal_log "cleanup_testcase_temp_files"
  if [ -n "${BASHUNIT_CURRENT_TEST_ID:-}" ]; then
    # The per-test marker avoids reading the folder for a test without files.
    # temp_file/temp_dir write it with the same <id>_ prefix, so cleanup removes
    # it too.
    if [ ! -e "$BASHUNIT_TEMP_DIR/${BASHUNIT_CURRENT_TEST_ID}_.mark" ]; then
      return 0
    fi
    # Probe the glob in pure bash first: most tests create no temp file, so
    # skipping the rm avoids a fork per test. A non-matching glob either
    # stays literal (nullglob off) or yields an empty array (nullglob on);
    # ${matches[0]:-} handles both under set -u, and [ -e ] is false in each
    # case. temp_file runs in a $(...) subshell, so a global flag could not
    # reach this trap; checking the filesystem is the only reliable signal.
    # Declare and assign separately: bash 3.0 does not expand a compound array
    # assignment attached to `local`, it stores the literal "(glob)" instead.
    local matches
    matches=("$BASHUNIT_TEMP_DIR/${BASHUNIT_CURRENT_TEST_ID}"_*)
    # The skip path must return success under set -e.
    if [ -e "${matches[0]:-}" ]; then
      bashunit::dependencies::run rm -rf "${matches[@]}"
    fi
  fi
}

function bashunit::cleanup_script_temp_files() {
  bashunit::internal_log "cleanup_script_temp_files"
  if [ -n "${BASHUNIT_CURRENT_SCRIPT_ID:-}" ]; then
    # The marker means script-level hooks created temporary files. Its absence
    # lets files without temporary output skip the rm fork.
    if [ ! -e "$BASHUNIT_TEMP_DIR/${BASHUNIT_CURRENT_SCRIPT_ID}_.mark" ]; then
      return 0
    fi
    bashunit::dependencies::run rm -rf "$BASHUNIT_TEMP_DIR/${BASHUNIT_CURRENT_SCRIPT_ID}"_*
  fi
}

function bashunit::print_line() {
  local length="${1:-70}" # Default to 70 if not passed
  local char="${2:--}"    # Default to '-' if not passed
  printf '%*s\n' "$length" '' | bashunit::dependencies::run tr ' ' "$char"
}

function bashunit::data_set() {
  local arg separator=""
  for arg in "$@"; do
    printf '%s' "$separator"
    bashunit::str::print_quoted "$arg"
    separator=" "
  done
  # Sentinel empty string at end
  printf " ''\n"
}
