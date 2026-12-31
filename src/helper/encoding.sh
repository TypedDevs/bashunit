#!/usr/bin/env bash

# base64 payload encoding and run-unique id generation.

function bashunit::helper::encode_base64() {
  local value="$1"

  # base64 of an empty text is empty, and would get lost when a line is read.
  if [ -z "$value" ]; then
    printf '%s' "$_BASHUNIT_BASE64_EMPTY_SENTINEL"
    return
  fi

  if [ "$_BASHUNIT_BASE64_WRAP_FLAG" = true ]; then
    printf '%s' "$value" | "$_BASHUNIT_BASE64" -w 0
  elif [ -n "$_BASHUNIT_BASE64" ]; then
    printf '%s' "$value" | "$_BASHUNIT_BASE64" | bashunit::dependencies::run tr -d '\n'
  else
    printf '%s' "$value" | bashunit::dependencies::run openssl enc -base64 -A
  fi
}


function bashunit::helper::decode_base64() {
  local value="$1"

  if [ -z "$value" ] || [ "$value" = "$_BASHUNIT_BASE64_EMPTY_SENTINEL" ]; then
    printf ''
    return
  fi

  if [ -n "$_BASHUNIT_BASE64" ]; then
    printf '%s' "$value" | "$_BASHUNIT_BASE64" -d
  else
    printf '%s' "$value" | bashunit::dependencies::run openssl enc -d -base64 -A
  fi
}


# Writes a process-unique id into _BASHUNIT_HELPER_ID_OUT.
# Arguments: $1 basename
_BASHUNIT_HELPER_ID_OUT=""
function bashunit::helper::generate_id() {
  local basename="$1"
  # Not through the helpers, because this runs for each test.
  local sanitized="${basename//[^a-zA-Z0-9_]/_}"
  case "${sanitized:0:1}" in
  [a-zA-Z_]) ;;
  *) sanitized="_$sanitized" ;;
  esac
  if bashunit::env::is_parallel_run_enabled; then
    local _chars='abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'
    local _suffix=''
    local _i
    for ((_i = 0; _i < 6; _i++)); do
      _suffix="$_suffix${_chars:RANDOM%${#_chars}:1}"
    done
    _BASHUNIT_HELPER_ID_OUT="${sanitized}_$$_${_suffix}"
  else
    _BASHUNIT_HELPER_ID_OUT="${sanitized}_$$"
  fi
}

