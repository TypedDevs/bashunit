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

  if [ ! -d "$expected" ] || [ -n "$(ls -A "$expected")" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" "to be empty, but it is not"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_is_directory_not_empty() {
  bashunit::assert::should_skip && return 0

  local expected="$1"

  if [ ! -d "$expected" ] || [ -z "$(ls -A "$expected")" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" "to not be empty, but it is"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_is_directory_readable() {
  bashunit::assert::should_skip && return 0

  local expected="$1"

  if [ ! -d "$expected" ] || [ ! -r "$expected" ] || [ ! -x "$expected" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" "to be readable, but it is not"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_is_directory_not_readable() {
  bashunit::assert::should_skip && return 0

  local expected="$1"

  if [ ! -d "$expected" ] || { [ -r "$expected" ] && [ -x "$expected" ]; }; then
    bashunit::assert::fail_with "${2:-}" "${expected}" "to not be readable, but it is"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_is_directory_writable() {
  bashunit::assert::should_skip && return 0

  local expected="$1"

  if [ ! -d "$expected" ] || [ ! -w "$expected" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" "to be writable, but it is not"
    return
  fi

  bashunit::state::add_assertions_passed
}

function assert_is_directory_not_writable() {
  bashunit::assert::should_skip && return 0

  local expected="$1"

  if [ ! -d "$expected" ] || [ -w "$expected" ]; then
    bashunit::assert::fail_with "${2:-}" "${expected}" "to not be writable, but it is"
    return
  fi

  bashunit::state::add_assertions_passed
}
