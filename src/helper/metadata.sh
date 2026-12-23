#!/usr/bin/env bash

_BASHUNIT_METADATA_KEY_OUT=""
_BASHUNIT_METADATA_INDEX_OUT=""
_BASHUNIT_METADATA_INDEX_LIMIT=64
_BASHUNIT_PROVIDER_MAP_INDEXED=false
_BASHUNIT_ANNOT_MAP_INDEXED=false

function bashunit::helper::metadata_key() {
  _BASHUNIT_METADATA_KEY_OUT=""
  # Spelled out, because a range such as a-z also has an ñ in some languages.
  case "$2" in
  '' | *[!abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_:]*) return ;;
  esac
  local escaped="${2//_/__}"
  # Escape underscores first so a colon cannot collide with a literal _c.
  _BASHUNIT_METADATA_KEY_OUT="_BASHUNIT_METADATA_${1}_${escaped//:/_c}"
}

function bashunit::helper::metadata_index_reset() {
  local group=$1 name
  shift
  [ "$#" -gt "$_BASHUNIT_METADATA_INDEX_LIMIT" ] || return 0
  for name in "$@"; do
    bashunit::helper::metadata_key "$group" "$name"
    [ -z "$_BASHUNIT_METADATA_KEY_OUT" ] || unset "$_BASHUNIT_METADATA_KEY_OUT"
  done
}

function bashunit::helper::metadata_index_record() {
  bashunit::helper::metadata_key "$1" "$2"
  # No variable can stand for this name, so the callers search their lists.
  [ -n "$_BASHUNIT_METADATA_KEY_OUT" ] || return 1
  local key=$_BASHUNIT_METADATA_KEY_OUT
  [ -z "${!key-}" ] || return 0
  if ! IFS= read -r "${key?}" <<<"$3"; then
    unset -v "${key?}"
    return 1
  fi
  export -n "${key?}"
}

function bashunit::helper::metadata_index_lookup() {
  _BASHUNIT_METADATA_INDEX_OUT=""
  bashunit::helper::metadata_key "$1" "$2"
  [ -n "$_BASHUNIT_METADATA_KEY_OUT" ] || return 0
  local key=$_BASHUNIT_METADATA_KEY_OUT
  _BASHUNIT_METADATA_INDEX_OUT="${!key-}"
}

function bashunit::helper::metadata_index_build() {
  local group=$1 name index=0
  shift
  [ "$#" -gt "$_BASHUNIT_METADATA_INDEX_LIMIT" ] || return 1
  for name in "$@"; do
    bashunit::helper::metadata_index_record "$group" "$name" "$index" || return 1
    index=$((index + 1))
  done
  return 0
}

# For the awk programs that read a test file: the name of the function that a line
# defines, or "". Bash takes almost any character in it, as in `test_año`,
# `test_with-dash` or `test_sum_::1::`. A `=` makes the line an array.
# shellcheck disable=SC2016 # awk expands these
_BASHUNIT_HELPER_AWK_DEFINED_NAME='
    function defined_name(line) {
      if (line !~ /^[[:space:]]*function[[:space:]]+[^[:space:](){}#;&|<>=$`"\047\\]+[[:space:]]*(\(\)|\{|#|\(|$)/ &&
          line !~ /^[[:space:]]*[^[:space:](){}#;&|<>=$`"\047\\]+[[:space:]]*\(\)/) {
        return ""
      }
      sub(/^[[:space:]]*(function[[:space:]]+)?/, "", line)
      # On Alpine, ".*" ends at a byte that is invalid in the locale.
      return match(line, /[[:space:]({#]/) ? substr(line, 1, RSTART - 1) : line
    }
'

_BASHUNIT_HELPER_SCAN_OUT=""

# Runs an awk program over a test file, into _BASHUNIT_HELPER_SCAN_OUT. BSD awk
# stops at a byte that is invalid in the current locale; the C locale takes any.
# The file is its input, because awk takes an argument such as x=1_test.sh for a
# variable.
# Arguments: $1 - awk program, $2 - path to the test script
function bashunit::helper::scan_script() {
  _BASHUNIT_HELPER_SCAN_OUT=$("$AWK" "$1" 2>/dev/null <"$2") ||
    _BASHUNIT_HELPER_SCAN_OUT=$(bashunit::dependencies::run env LC_ALL=C awk "$1" 2>/dev/null <"$2") || true
}
