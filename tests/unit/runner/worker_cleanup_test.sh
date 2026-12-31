#!/usr/bin/env bash

# Stub process termination inside subshells because the handler exits.
# shellcheck disable=SC2329
function _run_worker_cleanup() {
  local order=$1
  local owed=${2:-}
  (
    function bashunit::runner::stop_active_test() { printf 'active-test\n' >>"$order"; }
    function bashunit::runner::stop_test_processes() { printf 'stop %s %s\n' "$1" "$2" >>"$order"; }
    function tear_down_after_script() { printf 'file-teardown\n' >>"$order"; }

    _BASHUNIT_WORKER_TEST_PIDS="111 222"
    _BASHUNIT_FILE_TEARDOWN_PENDING=""

    if [ "$owed" = owed ]; then
      bashunit::runner::mark_file_teardown_pending "some_test.sh"
    fi

    bashunit::runner::cleanup_worker_on_signal
  ) >/dev/null 2>&1 || true
}

function test_the_worker_handler_stops_owned_processes_before_the_file_teardown() {
  local order
  order="$(bashunit::temp_dir worker_cleanup_owed)/order"

  _run_worker_cleanup "$order" owed

  assert_same "active-test
stop tree 111 222
file-teardown" "$(cat "$order")"
}

function test_the_worker_handler_runs_no_file_teardown_when_the_file_owes_none() {
  local order
  order="$(bashunit::temp_dir worker_cleanup_not_owed)/order"

  _run_worker_cleanup "$order"

  assert_same "active-test
stop tree 111 222" "$(cat "$order")"
}

function test_the_worker_handler_runs_the_file_teardown_only_once() {
  local order
  order="$(bashunit::temp_dir worker_cleanup_twice)/order"

  (
    function bashunit::runner::stop_active_test() { :; }
    function bashunit::runner::stop_test_processes() { :; }
    function tear_down_after_script() { printf 'file-teardown\n' >>"$order"; }
    function exit() { :; }

    bashunit::runner::mark_file_teardown_pending "some_test.sh"
    bashunit::runner::cleanup_worker_on_signal
    bashunit::runner::cleanup_worker_on_signal
  ) >/dev/null 2>&1 || true

  assert_same "file-teardown" "$(cat "$order")"
}

# The teardown of each worker has to end before the run does.
function test_a_signal_handler_waits_for_every_job() {
  local dir found
  dir="$(bashunit::temp_dir)"

  found=$(
    for name in a b c; do
      { sleep 0.1 && : >"$dir/$name"; } &
    done
    bashunit::runner::wait_for_jobs_in_handler
    cd "$dir" && echo *
  )

  assert_same "a b c" "$found"
}

# Bash 5.3 can still list a process as running that has ended. A `wait` in the teardown of a
# file would never return then.
function test_a_signal_handler_forgets_a_process_that_has_ended() {
  local pid
  (exit 0) &
  pid=$!
  wait "$pid"
  bashunit::spy disown

  bashunit::runner::wait_in_handler "$pid"

  assert_have_been_called_with_args disown "$pid"
}

function test_a_signal_handler_waits_for_a_process_that_runs() {
  local file
  file="$(bashunit::temp_dir)/ended"
  bashunit::spy disown
  { sleep 0.1 && : >"$file" && exit 3; } &

  bashunit::runner::wait_in_handler $!

  assert_file_exists "$file"
  assert_not_called disown
}

function test_a_signal_handler_forgets_a_job_that_is_no_child() {
  bashunit::mock jobs echo 1
  bashunit::spy disown

  bashunit::runner::wait_for_jobs_in_handler

  assert_have_been_called_with_args disown 1
}

# A process needs a moment to end after its signal. The guard, which stops what does not end by
# itself, must not run its whole time then. It is slow here to make this visible.
function test_a_signal_handler_does_not_wait_for_the_guard_when_the_test_ends() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Unix process signals" && return
  fi
  local dir real_sleep=$_BASHUNIT_SLEEP
  dir="$(bashunit::temp_dir)"
  printf '#!/bin/sh\n[ "$1" != 2 ] || { "%s" 20; : >"%s"; exit; }\nexec "%s" "$1"\n' \
    "$real_sleep" "$dir/guard" "$real_sleep" >"$dir/sleep"
  chmod +x "$dir/sleep"
  local _BASHUNIT_SLEEP="$dir/sleep" _BASHUNIT_RUN_OUTPUT_DIR="$dir/run"
  {
    sh -c "trap '\"$real_sleep\" 0.3; exit' TERM; : >'$dir/ready'; while :; do \"$real_sleep\" 0.05; done" &
    "$real_sleep" 30
  } 2>/dev/null &
  local root=$!
  while [ ! -f "$dir/ready" ]; do "$real_sleep" 0.05; done

  bashunit::runner::stop_test_processes tree "$root"

  assert_file_not_exists "$dir/guard"
}

function test_a_signal_while_a_worker_starts_leaves_the_file_teardown_to_the_worker() {
  local _BASHUNIT_FILE_WORKER_PIDS="" _BASHUNIT_FILE_TEARDOWN_PENDING=a_test.sh
  local _BASHUNIT_FILE_WORKER_STARTING="before:$!"
  sleep 0 &
  local pid=$!

  bashunit::runner::note_starting_file_worker

  assert_same " $pid" "$_BASHUNIT_FILE_WORKER_PIDS"
  assert_empty "$_BASHUNIT_FILE_TEARDOWN_PENDING"
}

function test_a_signal_before_a_worker_starts_leaves_the_file_teardown_to_the_main_process() {
  sleep 0 &
  local _BASHUNIT_FILE_WORKER_PIDS="" _BASHUNIT_FILE_TEARDOWN_PENDING=a_test.sh
  local _BASHUNIT_FILE_WORKER_STARTING="before:$!"

  bashunit::runner::note_starting_file_worker

  assert_empty "$_BASHUNIT_FILE_WORKER_PIDS"
  assert_same a_test.sh "$_BASHUNIT_FILE_TEARDOWN_PENDING"
}

# Bash 3.2 also runs the handler in a subshell that starts at the moment of the signal.
# @data_provider provide_signal_handlers
function test_a_signal_handler_does_nothing_in_a_subshell() {
  local setter=$1 handler=$2 output
  output=$(
    function trap() { [ "${2#SIG}" != TERM ] || COMMAND=$1; }
    eval "function $handler() { echo handled; }"
    "$setter" end_marker
    (eval "$COMMAND")
    printf '%s\n' "$(eval "$COMMAND")"
    eval "$COMMAND"
  )

  assert_same $'\nhandled' "$output"
}

function provide_signal_handlers() {
  bashunit::data_set bashunit::main::trap_signals bashunit::main::cleanup
  bashunit::data_set bashunit::runner::set_file_worker_traps bashunit::runner::cleanup_worker_on_signal
}

function test_stopping_processes_after_the_end_of_a_run_does_not_miss_the_scratch_directory() {
  local _BASHUNIT_RUN_OUTPUT_DIR output
  _BASHUNIT_RUN_OUTPUT_DIR="$(bashunit::temp_dir)/deleted"
  sleep 5 &
  local pid=$!

  output=$(bashunit::runner::stop_test_processes tree "$pid" 2>&1)

  # The ps of Git Bash prints a line of its own.
  assert_not_contains "disappeared" "$output"
  assert_directory_not_exists "$_BASHUNIT_RUN_OUTPUT_DIR"
}

# On Bash 3.0, a child that is stopped right after its start runs the EXIT trap of this shell.
function test_the_watchdog_cannot_run_the_exit_trap_of_the_run() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Unix process signals" && return
  fi
  local dir depth_before=$_BASHUNIT_ENV_EXIT_DEPTH
  dir="$(bashunit::temp_dir)"
  _WATCHDOG_REAL_SLEEP=$_BASHUNIT_SLEEP _WATCHDOG_DEPTH_FILE="$dir/depth"
  function sleep_of_the_watchdog() {
    if [ "$1" = 2 ]; then echo "$_BASHUNIT_ENV_EXIT_DEPTH" >"$_WATCHDOG_DEPTH_FILE"; fi
    "$_WATCHDOG_REAL_SLEEP" "$1"
  }
  local _BASHUNIT_SLEEP=sleep_of_the_watchdog _BASHUNIT_RUN_OUTPUT_DIR="$dir/run"
  # It ends when the watchdog has written the file.
  sh -c "trap '' TERM; while [ ! -s '$dir/depth' ]; do '$_WATCHDOG_REAL_SLEEP' 0.05; done" &

  bashunit::runner::stop_test_processes tree "$!"

  assert_same none "$(cat "$dir/depth")"
  assert_same "$depth_before" "$_BASHUNIT_ENV_EXIT_DEPTH"
}
