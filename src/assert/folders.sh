#!/usr/bin/env bash

function assert_directory_exists() {
  bashunit::assert::should_skip && return 0

  local expected="$1"

  if [ ! -d "$expected" ]; then
    local reason="to exist, but it does not"
    [ ! -e "$expected" ] || reason="to be a directory, but it is not"
    bashunit::assert::fail_with "${2:-}" "${expected}" "$reason"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_directory_not_exists() {
  bashunit::assert::should_skip && return 0

  local expected="$1"

  if [ -d "$expected" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" "to not exist, but it does"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_is_directory() {
  bashunit::assert::should_skip && return 0

  local expected="$1"

  if [ ! -d "$expected" ]; then
    local reason="to be a directory, but it does not exist"
    [ ! -e "$expected" ] || reason="to be a directory, but it is not"
    bashunit::assert::fail_with "${2:-}" "${expected}" "$reason"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_is_directory_empty() {
  bashunit::assert::should_skip && return 0

  local expected="$1"

  bashunit::assert::wrong_path_to_slot directory "$expected"
  local entries
  if [ -n "$_BASHUNIT_ASSERT_WRONG_PATH_OUT" ] ||
    ! entries=$(bashunit::dependencies::run ls -A "$expected") || [ -n "$entries" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" \
      "to be empty, ${_BASHUNIT_ASSERT_WRONG_PATH_OUT:-but it is not}"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_is_directory_not_empty() {
  bashunit::assert::should_skip && return 0

  local expected="$1"

  bashunit::assert::wrong_path_to_slot directory "$expected"
  if [ -n "$_BASHUNIT_ASSERT_WRONG_PATH_OUT" ] || [ -z "$(bashunit::dependencies::run ls -A "$expected")" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" \
      "to not be empty, ${_BASHUNIT_ASSERT_WRONG_PATH_OUT:-but it is}"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_is_directory_readable() {
  bashunit::assert::should_skip && return 0

  local expected="$1"

  bashunit::assert::wrong_path_to_slot directory "$expected"
  if [ -n "$_BASHUNIT_ASSERT_WRONG_PATH_OUT" ] || [ ! -r "$expected" ] || [ ! -x "$expected" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" \
      "to be readable, ${_BASHUNIT_ASSERT_WRONG_PATH_OUT:-but it is not}"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_is_directory_not_readable() {
  bashunit::assert::should_skip && return 0

  local expected="$1"

  bashunit::assert::wrong_path_to_slot directory "$expected"
  if [ -n "$_BASHUNIT_ASSERT_WRONG_PATH_OUT" ] || { [ -r "$expected" ] && [ -x "$expected" ]; }; then
    bashunit::assert::fail_with "${2:-}" "${expected}" \
      "to not be readable, ${_BASHUNIT_ASSERT_WRONG_PATH_OUT:-but it is}"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_is_directory_writable() {
  bashunit::assert::should_skip && return 0

  local expected="$1"

  bashunit::assert::wrong_path_to_slot directory "$expected"
  if [ -n "$_BASHUNIT_ASSERT_WRONG_PATH_OUT" ] || [ ! -w "$expected" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" \
      "to be writable, ${_BASHUNIT_ASSERT_WRONG_PATH_OUT:-but it is not}"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_is_directory_not_writable() {
  bashunit::assert::should_skip && return 0

  local expected="$1"

  bashunit::assert::wrong_path_to_slot directory "$expected"
  if [ -n "$_BASHUNIT_ASSERT_WRONG_PATH_OUT" ] || [ -w "$expected" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" \
      "to not be writable, ${_BASHUNIT_ASSERT_WRONG_PATH_OUT:-but it is}"
    return
  fi

  bashunit::state::add_assertions_passed
}
