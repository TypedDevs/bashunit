#!/usr/bin/env bash
set -euo pipefail

# Bash 5.2 and newer can run the EXIT trap of a shell in its child as well, when a
# signal stops the child right after its start. The larger the shell and the busier
# the machine, the likelier.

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

# With job control, Bash can print "[1]+ Terminated sleep 1" for a process that the hook
# stops. This depends on the moment, so ask for the option.
# @data_provider provide_modes
function test_a_file_hook_runs_without_job_control() {
  cat >>"$FIXTURE" <<'SH'
function set_up_before_script() { echo "options: $-" >>"$OPTIONS_LOG"; }
function tear_down_after_script() { echo "options: $-" >>"$OPTIONS_LOG"; }
function test_two() { assert_same 1 1; }
SH

  OPTIONS_LOG="$DIR/log" _run "$1"

  assert_same 2 "$(grep -c "^options: " "$DIR/log")"
  assert_not_matches "^options: .*m" "$(cat "$DIR/log")"
}
