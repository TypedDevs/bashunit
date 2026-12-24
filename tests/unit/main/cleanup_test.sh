#!/usr/bin/env bash

# bashunit::main::cleanup is the Ctrl-C handler. It kills the run's children,
# releases what the interrupted file still owes, and exits.
#
# Every call runs inside a subshell: the function ends in `exit`, and the call of
# pkill and the other cleanup calls have to be replaced before they run for real. Left
# alone, cleanup_run_output_dir would delete the live run's own scratch
# directory, which is the disappearing-scratch-dir shape of #1137.
#
# A signal is never sent here. Delivering SIGINT to a real run depends on job
# control and on which frame the shell is in when it lands, which under a loaded
# --parallel suite is not reproducible. What #1323 changed is the handler's body,
# and that is what these pin.
#
# Arguments: $1 - order log, $2 - "owed" to record a pending file teardown
#
# The definitions below shadow what cleanup calls, so shellcheck sees
# functions nothing in this file invokes.
# shellcheck disable=SC2329
function _run_cleanup() {
  local order=$1
  local owed=${2:-}
  CLEANUP_STATUS=0
  (
    # The real pkill would end the workers of the run that this test is in.
    function bashunit::dependencies::run() { printf '%s\n' "$1" >>"$order"; }
    function bashunit::runner::stop_active_test() { printf 'test\n' >>"$order"; }
    function bashunit::runner::stop_file_workers() { printf 'workers\n' >>"$order"; }
    function bashunit::env::ensure_run_output_dir() {
      [ -d "$_BASHUNIT_RUN_OUTPUT_DIR" ] || printf 'scratch\n' >>"$order"
      return 1
    }
    function bashunit::cleanup_script_temp_files() { printf 'temp-files\n' >>"$order"; }
    function bashunit::parallel::cleanup() { :; }
    function bashunit::env::cleanup_run_output_dir() { :; }
    function tear_down_after_script() { printf 'file-teardown\n' >>"$order"; }

    if [ "$owed" = owed ]; then
      bashunit::runner::mark_file_teardown_pending "some_test.sh"
    fi

    bashunit::main::cleanup
  ) >/dev/null 2>&1 || CLEANUP_STATUS=$?
}

function test_cleanup_runs_the_file_teardown_the_interrupted_run_still_owed() {
  local order
  order="$(bashunit::temp_dir cleanup_owed)/order"

  _run_cleanup "$order" owed

  # After the tests, so the per-test tear_down that a test subshell's EXIT trap runs
  # comes first as it does in a normal run. Before pkill, so the hook can stop a server
  # of the file, and before the temp-file sweep, so it still finds a bashunit::temp_file.
  assert_same "test
workers
file-teardown
pkill
temp-files" "$(cat "$order")"
}

function test_cleanup_runs_no_file_teardown_when_the_run_owes_none() {
  local order
  order="$(bashunit::temp_dir cleanup_not_owed)/order"

  _run_cleanup "$order"

  assert_same "test
workers
pkill
temp-files" "$(cat "$order")"
}

# `bashunit watch` goes on after a run that ends with an error, but not after Ctrl-C.
function test_cleanup_tells_its_watcher_that_the_run_was_stopped() {
  local dir
  dir="$(bashunit::temp_dir cleanup_watched)"

  _run_cleanup "$dir/order"
  assert_same 1 "$CLEANUP_STATUS"

  local _BASHUNIT_WATCH_CALLER=$PPID
  _run_cleanup "$dir/order"
  assert_same 130 "$CLEANUP_STATUS"
}

function test_cleanup_after_the_end_of_a_run_does_not_miss_the_scratch_directory() {
  local dir
  dir="$(bashunit::temp_dir cleanup_ended)"
  local _BASHUNIT_RUN_OUTPUT_DIR="$dir/deleted"

  _run_cleanup "$dir/order"

  assert_not_contains "scratch" "$(cat "$dir/order")"
}
