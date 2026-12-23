#!/usr/bin/env bash

# Fixture: hooks with commands that fail. $FAILING_HOOK is the one that does not handle it, and
# $HOW the way in which it fails.

function returns_three() {
  return 3
}

function falls_back() {
  local value
  value=$(returns_three) || value="fallback"
  echo "$value"
}

function fails_in_the_middle() {
  returns_three
  echo "$1: helper went on" >>"$LOG"
}

# Commands that fail in processes of their own, which nobody waits for.
function read_from_processes() {
  local line
  while IFS= read -r line; do
    echo "$1: read $line" >>"$LOG"
  done < <(echo "one" && false)
  while IFS= read -r line; do
    echo "$1: read $line" >>"$LOG"
  done < <(returns_three)
  # It reads first, because writing to a process that has ended kills the shell.
  echo "text" > >(read -r _ && returns_three)
}

function run_commands_of() {
  local first second third fourth
  first=$(false) || first="default"
  if ! second=$(returns_three); then second="default"; fi
  third=$(falls_back)
  fourth=$(cat /no/such/file 2>/dev/null) || fourth="status $?"
  echo "$1: $first, $second, $third, $fourth" >>"$LOG"
  case "$HOW" in
  processes) read_from_processes "$1" ;;
  processes_without_programs)
    bashunit::spy env
    local PATH=/no/such/folder
    read_from_processes "$1"
    ;;
  esac

  [ "$FAILING_HOOK" = "$1" ] || return 0
  case "$HOW" in
  substitution) first=$(returns_three) ;;
  helper) fails_in_the_middle "$1" ;;
  assertion) assert_same "expected" "actual" ;;
  loop) while read -r _; do returns_three; done < <(echo "one") ;;
  output) fails_in_the_middle "$1" > >(cat) ;;
  subshell)
    (
      returns_three
      echo "$1: behind the failure in the subshell" >>"$LOG"
    )
    ;;
  esac
  echo "$1: went on" >>"$LOG"
}

function set_up_before_script() { run_commands_of set_up_before_script; }
function set_up() { run_commands_of set_up; }
function tear_down() { run_commands_of tear_down; }
function tear_down_after_script() { run_commands_of tear_down_after_script; }

function test_with_hooks() {
  echo "test" >>"$LOG"
  assert_same 1 1
}
