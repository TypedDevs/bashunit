#!/usr/bin/env bash

# Prints how long a command took. Returns 126 or 127 when it could not run, 2 when it has a
# syntax error, and 0 otherwise, however it ended.
function bashunit::duration::measure_ms() {
  local command="$1" status=0

  local start_ns
  start_ns=$(bashunit::clock::now)

  # In a subshell, because the command can call exit.
  (eval "$command") >/dev/null 2>&1 || status=$?

  local end_ns
  end_ns=$(bashunit::clock::now)

  local elapsed_ms
  elapsed_ms=$(bashunit::math::calculate "($end_ns - $start_ns) / 1000000" | "$AWK" '{printf "%.0f", $1}')

  echo "$elapsed_ms"
  case "$status" in
  0) ;;
  126 | 127) return "$status" ;;
  # Bash reads a function without running it.
  *) eval "function _bashunit_duration_syntax() { :"$'\n'"$command"$'\n'"}" 2>/dev/null || return 2 ;;
  esac
}

_BASHUNIT_DURATION_MS_OUT=0
_BASHUNIT_DURATION_REASON_OUT=""

# Writes how long a command took into the first slot, and why it could not run into the
# second one. A typo in its name would be the fastest command of all.
function bashunit::duration::measure_to_slot() {
  _BASHUNIT_DURATION_REASON_OUT=""
  local status=0
  _BASHUNIT_DURATION_MS_OUT=$(bashunit::duration::measure_ms "$1") || status=$?
  local reason="to run, but it ended with exit status $status, which Bash uses for a command it cannot"
  case "$status" in
  0) ;;
  126) _BASHUNIT_DURATION_REASON_OUT="$reason execute" ;;
  127) _BASHUNIT_DURATION_REASON_OUT="$reason find" ;;
  *) _BASHUNIT_DURATION_REASON_OUT="to run, but it has a syntax error" ;;
  esac
}

function assert_duration() {
  bashunit::assert::should_skip && return 0

  local command="$1"
  local threshold_ms="$2"

  bashunit::duration::measure_to_slot "$command"
  if [ -n "$_BASHUNIT_DURATION_REASON_OUT" ]; then
    bashunit::assert::fail_with "" "$command" "$_BASHUNIT_DURATION_REASON_OUT"
    return
  fi
  local elapsed_ms=$_BASHUNIT_DURATION_MS_OUT

  if [ "$elapsed_ms" -gt "$threshold_ms" ]; then
    bashunit::assert::fail_with "" "$command" "to take at most $threshold_ms ms, but it took $elapsed_ms ms"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_duration_less_than() {
  bashunit::assert::should_skip && return 0

  local command="$1"
  local threshold_ms="$2"

  bashunit::duration::measure_to_slot "$command"
  if [ -n "$_BASHUNIT_DURATION_REASON_OUT" ]; then
    bashunit::assert::fail_with "" "$command" "$_BASHUNIT_DURATION_REASON_OUT"
    return
  fi
  local elapsed_ms=$_BASHUNIT_DURATION_MS_OUT

  if [ "$elapsed_ms" -ge "$threshold_ms" ]; then
    bashunit::assert::fail_with "" "$command" "to take less than $threshold_ms ms, but it took $elapsed_ms ms"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_duration_greater_than() {
  bashunit::assert::should_skip && return 0

  local command="$1"
  local threshold_ms="$2"

  bashunit::duration::measure_to_slot "$command"
  if [ -n "$_BASHUNIT_DURATION_REASON_OUT" ]; then
    bashunit::assert::fail_with "" "$command" "$_BASHUNIT_DURATION_REASON_OUT"
    return
  fi
  local elapsed_ms=$_BASHUNIT_DURATION_MS_OUT

  if [ "$elapsed_ms" -le "$threshold_ms" ]; then
    bashunit::assert::fail_with "" "$command" "to take more than $threshold_ms ms, but it took $elapsed_ms ms"
    return
  fi

  bashunit::state::add_assertions_passed
}
