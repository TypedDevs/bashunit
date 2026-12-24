#!/usr/bin/env bash

function bashunit::date::_bsd_to_epoch() {
  local input="$1" format
  local date_pattern='[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
  local time_pattern='[0-9][0-9]:[0-9][0-9]:[0-9][0-9]'
  # shellcheck disable=SC2254 # Date-shape glob patterns must expand unquoted.
  case "$input" in
  $date_pattern"T"${time_pattern}[+-][0-9][0-9][0-9][0-9]) format="%Y-%m-%dT%H:%M:%S%z" ;;
  $date_pattern"T"$time_pattern) format="%Y-%m-%dT%H:%M:%S" ;;
  $date_pattern" "$time_pattern) format="%Y-%m-%d %H:%M:%S" ;;
  $date_pattern)
    input="$input 00:00:00"
    format="%Y-%m-%d %H:%M:%S"
    ;;
  *) return 1 ;;
  esac
  # BSD date accepts an unparsed suffix, so validate the complete shape first.
  bashunit::dependencies::run date -j -f "$format" "$input" +%s 2>/dev/null
}

# Returns 1 for a day that its month does not have, and for a time zone that nobody has. The
# date of macOS and the one of BusyBox count on, so 2023-02-30 is March 2.
# Arguments: $1 - a date, with an offset without a colon
function bashunit::date::_is_real() {
  case "$1" in
  *[+-]0[0-9][0-5][0-9] | *[+-]1[0-4][0-5][0-9]) ;;
  *:[0-9][0-9][+-][0-9][0-9][0-9][0-9]) return 1 ;;
  esac
  case "$1" in [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]*) ;; *) return 0 ;; esac
  local year=$((10#${1:0:4})) month=$((10#${1:5:2})) day=$((10#${1:8:2})) days=31
  case "$month" in
  4 | 6 | 9 | 11) days=30 ;;
  2)
    days=28
    if [ $((year % 4)) -eq 0 ] && { [ $((year % 100)) -ne 0 ] || [ $((year % 400)) -eq 0 ]; }; then
      days=29
    fi
    ;;
  esac
  [ "$day" -ge 1 ] && [ "$day" -le "$days" ]
}

function bashunit::date::to_epoch() {
  local input="$1"

  # GNU date treats an empty or blank input as today; date assertions must reject it.
  if [ -z "${input//[[:space:]]/}" ]; then
    echo "$input"
    return 1
  fi

  # Already epoch seconds (all digits)
  case "$input" in
  *[!0-9]*) ;; # contains non-digits, continue to ISO parsing
  *)
    echo "$input"
    return 0
    ;;
  esac

  case "$input" in
  *[+-][0-9][0-9]:[0-9][0-9]) input="${input%:??}${input##*:}" ;;
  esac

  if ! bashunit::date::_is_real "$input"; then
    echo "$1"
    return 1
  fi

  # Handle Z (UTC) suffix explicitly: BusyBox needs TZ=UTC, BSD needs +0000
  case "$input" in
  *Z)
    local utc_input="${input%Z}"
    local utc_norm="${utc_input/T/ }"
    local epoch
    # GNU/BusyBox: parse in explicit UTC
    epoch=$(TZ=UTC bashunit::dependencies::run date -d "$utc_input" +%s 2>/dev/null) && { echo "$epoch"; return 0; }
    epoch=$(TZ=UTC bashunit::dependencies::run date -d "$utc_norm" +%s 2>/dev/null) && { echo "$epoch"; return 0; }
    # BSD: use +0000 offset which %z understands
    epoch=$(bashunit::date::_bsd_to_epoch "${utc_input}+0000") && { echo "$epoch"; return 0; }
    echo "$input"
    return 1
    ;;
  esac

  # Normalize ISO 8601: replace T with space, strip tz offset
  local normalized="$input"
  normalized="${normalized/T/ }"
  # Strip timezone offset (+HHMM or -HHMM) at end for initial parsing
  case "$normalized" in
  *[+-][0-9][0-9][0-9][0-9])
    normalized="${normalized%[+-][0-9][0-9][0-9][0-9]}"
    ;;
  esac

  # Format conversion (GNU vs BSD date)
  local epoch
  # Try GNU date first (-d flag) with original input
  epoch=$(bashunit::dependencies::run date -d "$input" +%s 2>/dev/null) && {
    echo "$epoch"
    return 0
  }
  # If input has timezone offset, parse in UTC and adjust manually (BusyBox)
  case "$input" in
  *[+-][0-9][0-9][0-9][0-9])
    epoch=$(TZ=UTC bashunit::dependencies::run date -d "$normalized" +%s 2>/dev/null) && {
      local ilen=${#input}
      local ostart=$((ilen - 5))
      local osign="${input:$ostart:1}"
      local ohh="${input:$((ostart + 1)):2}"
      local omm="${input:$((ostart + 3)):2}"
      local osecs=$(( (10#$ohh * 3600) + (10#$omm * 60) ))
      if [ "$osign" = "+" ]; then
        osecs=$(( -osecs ))
      fi
      echo $(( epoch + osecs ))
      return 0
    }
    ;;
  esac
  # Try GNU date with normalized (space-separated) input
  if [ "$normalized" != "$input" ]; then
    epoch=$(bashunit::dependencies::run date -d "$normalized" +%s 2>/dev/null) && {
      echo "$epoch"
      return 0
    }
  fi
  epoch=$(bashunit::date::_bsd_to_epoch "$input") && {
    echo "$epoch"
    return 0
  }

  # Unsupported format
  echo "$1"
  return 1
}

_BASHUNIT_DATE_EPOCHS_OUT=()

# Resolves the dates into _BASHUNIT_DATE_EPOCHS_OUT, or fails the assertion at the first
# invalid one: a calculation with it could print an error, or take it for a zero.
function bashunit::date::_epochs_or_fail() {
  local input epoch
  _BASHUNIT_DATE_EPOCHS_OUT=()
  for input in "$@"; do
    if ! epoch="$(bashunit::date::to_epoch "$input")"; then
      bashunit::assert::fail_with "" "$input" "to be a valid date"
      return 1
    fi
    _BASHUNIT_DATE_EPOCHS_OUT[${#_BASHUNIT_DATE_EPOCHS_OUT[@]}]=$epoch
  done
}

function assert_date_equals() {
  bashunit::assert::should_skip && return 0

  if ! bashunit::date::_epochs_or_fail "$1" "$2"; then
    bashunit::assert::status_of_failure
    return
  fi
  local expected=${_BASHUNIT_DATE_EPOCHS_OUT[0]} actual=${_BASHUNIT_DATE_EPOCHS_OUT[1]}

  if [ "$actual" -ne "$expected" ]; then
    bashunit::assert::fail_with "" "${actual}" "to be equal to" "${expected}"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_date_before() {
  bashunit::assert::should_skip && return 0

  if ! bashunit::date::_epochs_or_fail "$1" "$2"; then
    bashunit::assert::status_of_failure
    return
  fi
  local expected=${_BASHUNIT_DATE_EPOCHS_OUT[0]} actual=${_BASHUNIT_DATE_EPOCHS_OUT[1]}

  if [ "$actual" -ge "$expected" ]; then
    bashunit::assert::fail_with "" "${actual}" "to be before" "${expected}"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_date_after() {
  bashunit::assert::should_skip && return 0

  if ! bashunit::date::_epochs_or_fail "$1" "$2"; then
    bashunit::assert::status_of_failure
    return
  fi
  local expected=${_BASHUNIT_DATE_EPOCHS_OUT[0]} actual=${_BASHUNIT_DATE_EPOCHS_OUT[1]}

  if [ "$actual" -le "$expected" ]; then
    bashunit::assert::fail_with "" "${actual}" "to be after" "${expected}"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_date_within_range() {
  bashunit::assert::should_skip && return 0

  if ! bashunit::date::_epochs_or_fail "$1" "$2" "$3"; then
    bashunit::assert::status_of_failure
    return
  fi
  local from=${_BASHUNIT_DATE_EPOCHS_OUT[0]} to=${_BASHUNIT_DATE_EPOCHS_OUT[1]} actual=${_BASHUNIT_DATE_EPOCHS_OUT[2]}

  if [ "$actual" -lt "$from" ] || [ "$actual" -gt "$to" ]; then
    bashunit::assert::fail_with "" "${actual}" "to be between" "${from} and ${to}"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_date_within_delta() {
  bashunit::assert::should_skip && return 0

  if ! bashunit::date::_epochs_or_fail "$1" "$2"; then
    bashunit::assert::status_of_failure
    return
  fi
  local expected=${_BASHUNIT_DATE_EPOCHS_OUT[0]} actual=${_BASHUNIT_DATE_EPOCHS_OUT[1]}
  local delta="$3"

  local diff=$((actual - expected))
  if [ "$diff" -lt 0 ]; then
    diff=$((-diff))
  fi

  if [ "$diff" -gt "$delta" ]; then
    bashunit::assert::fail_with "" "${actual}" "to be within" "${delta} seconds of ${expected}"
    return
  fi

  bashunit::state::add_assertions_passed
}
