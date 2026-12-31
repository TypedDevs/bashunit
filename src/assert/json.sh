#!/usr/bin/env bash

# Skip JSON assertions when jq is unavailable.
# Returns 0 with jq available, 1 after marking the test skipped.
function bashunit::assert_json::require_jq() {
  if ! bashunit::dependencies::has jq; then
    bashunit::skip::__mark "jq is required for JSON assertions"
    return 1
  fi
  return 0
}

_BASHUNIT_ASSERT_JSON_HAS_PATH_OUT=false

# Writes into the slot whether a JSON text has a path, also when its value is null. Fails
# the assertion and returns 1 for a text or a path that jq cannot read.
# Arguments: $1 - the path, $2 - the JSON text
function bashunit::assert_json::_find_path_or_fail() {
  if ! builtin printf '%s' "$2" | bashunit::dependencies::run jq -e 'true' >/dev/null 2>&1; then
    bashunit::assert::fail_with "" "$2" "to be valid JSON"
    return 1
  fi

  if ! _BASHUNIT_ASSERT_JSON_HAS_PATH_OUT=$(builtin printf '%s' "$2" | bashunit::dependencies::run jq -r \
    "(path($1)) as \$path | if \$path == [] then true else any(paths; . == \$path) end" \
    2>/dev/null); then
    bashunit::assert::fail_with "" "$2" "to use a valid key path" "$1"
    return 1
  fi
}

function assert_json_key_exists() {
  bashunit::assert::should_skip && return 0
  bashunit::assert_json::require_jq || return 0

  local key="$1"
  local json="$2"

  local result
  if ! result=$(builtin printf '%s' "$json" | bashunit::dependencies::run jq -e "$key" 2>/dev/null) ||
    [ "$result" = "null" ]; then
    bashunit::assert::fail_with "" "${json}" "to have key" "${key}"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_json_key_not_exists() {
  bashunit::assert::should_skip && return 0
  if [ "$#" -lt 2 ]; then
    bashunit::assert::usage_error "${FUNCNAME[0]}" 2 "key, json" "$#"
    return 2
  fi
  bashunit::assert_json::require_jq || return 0

  local key="$1"
  local json="$2"

  if ! bashunit::assert_json::_find_path_or_fail "$key" "$json"; then
    bashunit::assert::status_of_failure
    return
  fi

  if [ "$_BASHUNIT_ASSERT_JSON_HAS_PATH_OUT" = true ]; then
    bashunit::assert::fail_with "" "${json}" "to not have key" "${key}"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_json_contains() {
  bashunit::assert::should_skip && return 0
  bashunit::assert_json::require_jq || return 0

  local key="$1"
  local expected="$2"
  local json="$3"

  local result found=true
  result=$(builtin printf '%s' "$json" | bashunit::dependencies::run jq -e -r "$key" 2>/dev/null) || found=false
  # Git Bash can lose the status. A text has quotes without -r, the values have none.
  case "$result" in null | false | "")
    if [ "$(builtin printf '%s' "$json" | bashunit::dependencies::run jq "$key" 2>/dev/null)" = "$result" ]; then
      found=false
    fi
    ;;
  esac
  if [ "$found" = false ]; then
    bashunit::assert::fail_with "" "${json}" "to have key" "${key}"
    return
  fi

  if [ "$result" != "$expected" ]; then
    bashunit::assert::fail_with "" "${expected}" "but got " "${result}"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_json_equals() {
  bashunit::assert::should_skip && return 0
  bashunit::assert_json::require_jq || return 0

  local expected="$1"
  local actual="$2"

  # jq prints nothing for a text that is no JSON, or for no text at all, so two of them
  # would be equal.
  local side sorted expected_sorted=""
  for side in "$expected" "$actual"; do
    sorted=$(builtin printf '%s' "$side" | bashunit::dependencies::run jq -S '.' 2>/dev/null) || sorted=""
    if [ -z "$sorted" ]; then
      bashunit::assert::fail_with "" "$side" "to be valid JSON"
      return
    fi
    expected_sorted=${expected_sorted:-$sorted}
  done

  if [ "$expected_sorted" != "$sorted" ]; then
    bashunit::assert::fail_with "" "${expected}" "but got " "${actual}"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_json_length() {
  bashunit::assert::should_skip && return 0
  if [ "$#" -lt 3 ]; then
    bashunit::assert::usage_error "${FUNCNAME[0]}" 3 "expected, key, json" "$#"
    return 2
  fi

  local expected="$1"
  local key="$2"
  local json="$3"

  case "$expected" in
  '' | *[!0-9]*)
    bashunit::assert::usage_error_detail "${FUNCNAME[0]}" \
      "expects a non-negative integer length, got '$expected'"
    return 2
    ;;
  esac

  bashunit::assert_json::require_jq || return 0

  if ! bashunit::assert_json::_find_path_or_fail "$key" "$json"; then
    bashunit::assert::status_of_failure
    return
  fi
  if [ "$_BASHUNIT_ASSERT_JSON_HAS_PATH_OUT" != true ]; then
    bashunit::assert::fail_with "" "${json}" "to have path" "${key}"
    return
  fi

  local actual
  local length_filter
  length_filter="$key | if type == \"array\" or type == \"object\" or type == \"string\""
  length_filter="$length_filter then length else error(\"unsupported type\") end"
  if ! actual=$(builtin printf '%s' "$json" | bashunit::dependencies::run jq -r "$length_filter" 2>/dev/null); then
    bashunit::assert::fail_with "" "${json}" "to have a measurable length at path" "${key}"
    return
  fi

  if [ "$actual" != "$expected" ]; then
    bashunit::assert::fail_with "" "${expected}" "but got " "${actual}"
    return
  fi

  bashunit::state::add_assertions_passed
}
