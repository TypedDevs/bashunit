#!/usr/bin/env bash
set -euo pipefail

function set_up_before_script() {
  bashunit::skip_if "bashunit::check_os::is_windows" "Git Bash needs the DLLs next to its programs"
}

# Runs bashunit with a PATH that has the usual programs, but not this one.
# Arguments: $1 - the missing program, $@ - the arguments of bashunit
function run_without() {
  local missing=$1 dir name path
  shift
  dir="$(bashunit::temp_dir)"
  for name in awk base64 bash basename cat chmod cksum cut date dirname env grep head ls mkdir mktemp mv \
    openssl perl ps rm sed sleep sort stat tail tput tr uname wc; do
    path=$(type -P "$name") || continue
    [ "$name" = "$missing" ] || printf '#!/bin/sh\nexec "%s" "$@"\n' "$path" >"$dir/$name"
  done
  chmod +x "$dir"/*
  PATH=$dir "$BASH" ./bashunit --skip-env-file "$@"
}

# @data_provider provide_required_programs
function test_a_missing_program_is_named() {
  local ec=0 output
  output=$(run_without "$1" --version 2>&1) || ec=$?

  assert_same 1 "$ec"
  assert_same "bashunit: cannot find these programs in PATH: $1" "$output"
}

function test_a_failure_is_complete_without_base64() {
  bashunit::skip_unless_command openssl
  local file output
  file="$(bashunit::temp_dir)/a_test.sh"
  printf 'function test_without_base64() { assert_same expected actual; }\n' >"$file"

  output=$(run_without base64 "$file" 2>&1) || true

  assert_not_contains "command not found" "$output"
  assert_contains "Without base64" "$output"
  assert_contains "'expected'" "$output"
  assert_contains "'actual'" "$output"
}

function test_openssl_is_only_needed_without_base64() {
  local dir ec=0
  dir="$(bashunit::temp_dir)"
  printf 'function test_without_openssl() { assert_true true; }\n' >"$dir/a_test.sh"

  run_without openssl "$dir/a_test.sh" >/dev/null 2>&1 || ec=$?

  assert_same 0 "$ec"
}

function provide_required_programs() {
  bashunit::data_set awk
  bashunit::data_set cat
  bashunit::data_set grep
  bashunit::data_set mktemp
}
