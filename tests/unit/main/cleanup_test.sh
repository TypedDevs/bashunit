#!/usr/bin/env bash

# bashunit::main::cleanup is the Ctrl-C handler. It runs in a subshell, because it exits, and
# with doubles, because the real calls would end this run and delete its folder. No signal is
# sent here: when it arrives depends on the machine.
#
# Arguments: $1 - order log, $2 - "owed" to record a pending file teardown
# The handler calls the functions below.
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

  # After the tear_down of the test. Before pkill, so that the hook can stop a server, and before
  # the temporary files go, so that it still finds its own.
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
