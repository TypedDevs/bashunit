#!/usr/bin/env bash

# Parsing the @revs/@its/@max_ms markers above a bench function.

# Reject present markers with malformed values instead of running a different
# benchmark by falling back to defaults. Arguments are line, marker and value.
function bashunit::benchmark::reject_malformed_marker() {
  local annotation=$1
  local marker=$2
  local extracted=$3

  [ -n "$extracted" ] && return 0
  case "$annotation" in
  *"@$marker="*) ;;
  *) return 0 ;;
  esac

  printf "%sError: @%s in '%s' is not a valid value.%s\n" \
    "${_BASHUNIT_COLOR_FAILED}" "$marker" "$annotation" "${_BASHUNIT_COLOR_DEFAULT}" >&2
  return 1
}


# Prints the number behind a marker, such as 5 for "# @revs=5".
# Arguments: $1 - the comment, $2 - the marker, $3 - its characters (default: 0-9)
function bashunit::benchmark::annotation_number() {
  local characters=${3:-0-9}
  echo "$1" | bashunit::dependencies::run env LC_ALL=C sed -n "s/.*@$2=\([$characters][$characters]*\).*/\1/p"
}

function bashunit::benchmark::parse_annotations() {
  local fn_name=$1
  local script=$2
  local revs=1
  local its=1
  local max_ms=""

  bashunit::helper::scan_script "$_BASHUNIT_HELPER_AWK_DEFINED_NAME"'
    defined_name($0) == "'"$fn_name"'" { print prev; exit }
    { prev = $0 }
  ' "$script"
  local annotation=$_BASHUNIT_HELPER_SCAN_OUT

  local _extracted
  _extracted=$(bashunit::benchmark::annotation_number "$annotation" revs)
  if [ -n "$_extracted" ]; then
    revs="$_extracted"
  else
    _extracted=$(bashunit::benchmark::annotation_number "$annotation" revolutions)
    if [ -n "$_extracted" ]; then
      revs="$_extracted"
    fi
  fi
  bashunit::benchmark::reject_malformed_marker "$annotation" "revs" "$_extracted" || return 1
  bashunit::benchmark::reject_malformed_marker "$annotation" "revolutions" "$_extracted" || return 1

  _extracted=$(bashunit::benchmark::annotation_number "$annotation" its)
  if [ -n "$_extracted" ]; then
    its="$_extracted"
  else
    _extracted=$(bashunit::benchmark::annotation_number "$annotation" iterations)
    if [ -n "$_extracted" ]; then
      its="$_extracted"
    fi
  fi
  bashunit::benchmark::reject_malformed_marker "$annotation" "its" "$_extracted" || return 1
  bashunit::benchmark::reject_malformed_marker "$annotation" "iterations" "$_extracted" || return 1

  _extracted=$(bashunit::benchmark::annotation_number "$annotation" max_ms 0-9.)
  if [ -n "$_extracted" ]; then
    max_ms="$_extracted"
  fi
  bashunit::benchmark::reject_malformed_marker "$annotation" "max_ms" "$max_ms" || return 1

  if [ -n "$max_ms" ]; then
    echo "$revs" "$its" "$max_ms"
  else
    echo "$revs" "$its"
  fi
}

