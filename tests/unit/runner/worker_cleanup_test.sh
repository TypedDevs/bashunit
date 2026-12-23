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
