#!/usr/bin/env bash

# Helpers for test files.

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
# Writes the "<id>_" prefix of a new temporary file into the slot: the id of the test, or of
# the script, as in set_up_before_script. Marks that this owner has files in
# BASHUNIT_TEMP_DIR, so the cleanup does not have to read the directory.
# Without an owner, there is no prefix, and no cleanup looks for the file.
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
    # No marker, no files. It has the same prefix, so the cleanup removes it too.
    if [ ! -e "$BASHUNIT_TEMP_DIR/${BASHUNIT_CURRENT_TEST_ID}_.mark" ]; then
      return 0
    fi
    # Without a match, the pattern stays as it is, or the array is empty with nullglob on.
    # `${matches[0]:-}` covers both under set -u.
    # Not in one line with `local`: Bash 3.0 would store the text "(pattern)".
    local matches
    matches=("$BASHUNIT_TEMP_DIR/${BASHUNIT_CURRENT_TEST_ID}"_*)
    # With `if`, because the last status must be 0 under set -e.
    if [ -e "${matches[0]:-}" ]; then
      bashunit::dependencies::run rm -rf "${matches[@]}"
    fi
  fi
}

function bashunit::cleanup_script_temp_files() {
  bashunit::internal_log "cleanup_script_temp_files"
  if [ -n "${BASHUNIT_CURRENT_SCRIPT_ID:-}" ]; then
    if [ ! -e "$BASHUNIT_TEMP_DIR/${BASHUNIT_CURRENT_SCRIPT_ID}_.mark" ]; then
      return 0
    fi
    bashunit::dependencies::run rm -rf "$BASHUNIT_TEMP_DIR/${BASHUNIT_CURRENT_SCRIPT_ID}"_*
  fi
}

function bashunit::print_line() {
  local length="${1:-70}"
  local char="${2:--}"
  printf '%*s\n' "$length" '' | bashunit::dependencies::run tr ' ' "$char"
}

function bashunit::data_set() {
  local arg separator=""
  for arg in "$@"; do
    printf '%s' "$separator"
    bashunit::str::print_quoted "$arg"
    separator=" "
  done
  # An empty value ends the row, see parse_data_provider_args.
  printf " ''\n"
}
