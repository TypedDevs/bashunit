#!/usr/bin/env bash

# Per-test `# @timeout`, `# @retry` and `# @skip` annotations.
#
# The scan itself lives in bashunit::helper::build_provider_map: that pass
# already walks every test file once, in the main shell, and the fork budget
# allows no second awk per file. This module owns the map it fills, the
# lookups over it and the validation of the values it carries.

_BASHUNIT_ANNOT_MAP_FNS=()
_BASHUNIT_ANNOT_MAP_TIMEOUTS=()
_BASHUNIT_ANNOT_MAP_RETRIES=()
_BASHUNIT_ANNOT_MAP_SKIPS=()
_BASHUNIT_ANNOT_MAP_REASONS=()

_BASHUNIT_ANNOT_TIMEOUT_OUT=""
_BASHUNIT_ANNOT_RETRY_OUT=""
_BASHUNIT_ANNOT_SKIP_OUT="false"
_BASHUNIT_ANNOT_REASON_OUT=""

##
# Empties the map. Called whenever the provider pass starts a new file.
##
function bashunit::helper::annotations_reset() {
  bashunit::helper::metadata_index_reset ANNOT \
    "${_BASHUNIT_ANNOT_MAP_FNS[@]+"${_BASHUNIT_ANNOT_MAP_FNS[@]}"}"
  _BASHUNIT_ANNOT_MAP_INDEXED=false
  _BASHUNIT_ANNOT_MAP_FNS=()
  _BASHUNIT_ANNOT_MAP_TIMEOUTS=()
  _BASHUNIT_ANNOT_MAP_RETRIES=()
  _BASHUNIT_ANNOT_MAP_SKIPS=()
  _BASHUNIT_ANNOT_MAP_REASONS=()
}

##
# Records one function's annotations, as emitted by the provider pass.
# Arguments: $1 - function, $2 - raw timeout, $3 - raw retry, $4 - skip (0|1),
#            $5 - skip reason
##
function bashunit::helper::annotations_record() {
  local count=${#_BASHUNIT_ANNOT_MAP_FNS[@]}
  _BASHUNIT_ANNOT_MAP_INDEXED=false
  _BASHUNIT_ANNOT_MAP_FNS[count]="$1"
  _BASHUNIT_ANNOT_MAP_TIMEOUTS[count]="$2"
  _BASHUNIT_ANNOT_MAP_RETRIES[count]="$3"
  _BASHUNIT_ANNOT_MAP_SKIPS[count]="$4"
  _BASHUNIT_ANNOT_MAP_REASONS[count]="$5"
}

##
# Pure-bash lookup against the cached map. Writes the raw values into
# _BASHUNIT_ANNOT_TIMEOUT_OUT, _BASHUNIT_ANNOT_RETRY_OUT,
# _BASHUNIT_ANNOT_SKIP_OUT and _BASHUNIT_ANNOT_REASON_OUT.
# Arguments: $1 - test-function name
##
function bashunit::helper::annotations_for_function() {
  local function_name=$1 index=0
  local total=${#_BASHUNIT_ANNOT_MAP_FNS[@]}
  _BASHUNIT_ANNOT_TIMEOUT_OUT=""
  _BASHUNIT_ANNOT_RETRY_OUT=""
  _BASHUNIT_ANNOT_SKIP_OUT="false"
  _BASHUNIT_ANNOT_REASON_OUT=""
  [ "$total" -gt 0 ] || return 0

  if [ "$_BASHUNIT_ANNOT_MAP_INDEXED" = true ]; then
    bashunit::helper::metadata_index_lookup ANNOT "$function_name"
    index=$_BASHUNIT_METADATA_INDEX_OUT
    [ -n "$index" ] || return 0
  else
    while [ "$index" -lt "$total" ]; do
      [ "${_BASHUNIT_ANNOT_MAP_FNS[index]}" != "$function_name" ] || break
      index=$((index + 1))
    done
    [ "$index" -lt "$total" ] || return 0
  fi
  _BASHUNIT_ANNOT_TIMEOUT_OUT="${_BASHUNIT_ANNOT_MAP_TIMEOUTS[index]}"
  _BASHUNIT_ANNOT_RETRY_OUT="${_BASHUNIT_ANNOT_MAP_RETRIES[index]}"
  if [ "${_BASHUNIT_ANNOT_MAP_SKIPS[index]}" = "1" ]; then
    _BASHUNIT_ANNOT_SKIP_OUT="true"
  fi
  _BASHUNIT_ANNOT_REASON_OUT="${_BASHUNIT_ANNOT_MAP_REASONS[index]}"
}

# Reject invalid annotations instead of silently running different settings.
# Return failure to the caller so the file's teardown runs before aborting.
# Argument is the scanned script.
function bashunit::helper::annotations_validate() {
  local script=$1
  local i=0
  local total=${#_BASHUNIT_ANNOT_MAP_FNS[@]}
  local fn value

  while [ "$i" -lt "$total" ]; do
    fn="${_BASHUNIT_ANNOT_MAP_FNS[i]}"

    value="${_BASHUNIT_ANNOT_MAP_TIMEOUTS[i]}"
    if [ -n "$value" ]; then
      if ! bashunit::math::count_to_slot "$value"; then
        bashunit::helper::_annotations_reject "$script" "$fn" "timeout" "$value"
        return 1
      fi
      _BASHUNIT_ANNOT_MAP_TIMEOUTS[i]=$_BASHUNIT_MATH_COUNT_OUT
    fi

    value="${_BASHUNIT_ANNOT_MAP_RETRIES[i]}"
    if [ -n "$value" ]; then
      if ! bashunit::math::count_to_slot "$value"; then
        bashunit::helper::_annotations_reject "$script" "$fn" "retry" "$value"
        return 1
      fi
      _BASHUNIT_ANNOT_MAP_RETRIES[i]=$_BASHUNIT_MATH_COUNT_OUT
    fi

    i=$((i + 1))
  done
}

# The rejection the validator last reported. The caller records it as a failed
# test, and building the wording once here is what keeps that report entry and
# the stderr line above from drifting apart.
_BASHUNIT_ANNOT_REJECT_FN_OUT=""
_BASHUNIT_ANNOT_REJECT_MSG_OUT=""

##
# Arguments: $1 - script, $2 - function, $3 - marker, $4 - offending value
##
function bashunit::helper::_annotations_reject() {
  _BASHUNIT_ANNOT_REJECT_FN_OUT=$2
  local limit=""
  case "$4" in *[!0-9]*) ;; *) limit=" up to $_BASHUNIT_MATH_MAX_COUNT" ;; esac
  _BASHUNIT_ANNOT_REJECT_MSG_OUT="@$3 '$4' above $2 in $1 is not a non-negative integer$limit."
  printf "%sError: %s%s\n" \
    "${_BASHUNIT_COLOR_FAILED}" "$_BASHUNIT_ANNOT_REJECT_MSG_OUT" \
    "${_BASHUNIT_COLOR_DEFAULT}" >&2
}
