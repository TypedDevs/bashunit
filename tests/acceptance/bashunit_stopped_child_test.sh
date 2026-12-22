#!/usr/bin/env bash
set -euo pipefail

# Bash 5.2 and newer can run the EXIT trap of a shell in its child as well, when a
# signal stops the child right after its start. The larger the shell, the likelier.

function set_up() {
  DIR="$(bashunit::temp_dir)"
  FIXTURE="$DIR/stopped_test.sh"
  cat >"$FIXTURE" <<'SH'
function start_and_stop() {
  local i
  for i in 1 2 3 4 5 6 7 8 9 10; do
    # Short, because Bash 3 can lose the signal.
    sleep 1 &
    kill $!
  done
  wait 2>/dev/null
}
SH
}

function _run() {
  STATUS=0
  ./bashunit --skip-env-file --no-color "$@" "$FIXTURE" >"$DIR/stdout" 2>"$DIR/stderr" || STATUS=$?
  TOTALS=$(grep '^Tests:' "$DIR/stdout" | tr -s ' ')
}

function provide_modes() {
  bashunit::data_set --no-parallel
  bashunit::data_set --parallel
}

# The runner stops the process that watches the time as soon as a test ends.
# @data_provider provide_modes
function test_a_run_with_a_timeout_keeps_its_failure_details() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Unix process signals" && return
  fi
  local i
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    printf 'function %s() { assert_same 1 1; }\n' "test_quick_$i" >>"$FIXTURE"
  done
  printf 'function %s() { assert_same "the details" ""; }\n' test_failing >>"$FIXTURE"

  _run "$1" --test-timeout 5

  assert_same "1 Tests: 20 passed, 1 failed, 21 total" "$STATUS $TOTALS"
  assert_contains "|    Expected 'the details'" "$(cat "$DIR/stdout")"
  assert_empty "$(cat "$DIR/stderr")"
}

# @data_provider provide_modes
function test_tear_down_runs_once_when_the_test_stops_its_processes() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Unix process signals" && return
  fi
  cat >>"$FIXTURE" <<'SH'
function tear_down() { echo "tear_down" >>"$TEAR_DOWN_LOG"; }
function test_stops_processes() {
  start_and_stop
  assert_same 1 1
}
SH

  TEAR_DOWN_LOG="$DIR/log" _run "$1"

  assert_same "0 Tests: 1 passed, 1 total" "$STATUS $TOTALS"
  assert_same "tear_down" "$(cat "$DIR/log")"
}

# @data_provider provide_modes
function test_a_file_hook_can_stop_its_processes() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Unix process signals" && return
  fi
  cat >>"$FIXTURE" <<'SH'
function set_up_before_script() { start_and_stop; }
function tear_down_after_script() { start_and_stop; }
function test_plain() { assert_same 1 1; }
SH

  _run "$1"

  assert_same "0 Tests: 1 passed, 1 total" "$STATUS $TOTALS"
  assert_empty "$(cat "$DIR/stderr")"
}
