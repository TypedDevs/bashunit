#!/usr/bin/env bash

_BASHUNIT_RUNNER_TEAR_DOWN_STARTED=false
_BASHUNIT_RUNNER_RESULT_WRITTEN=false
_BASHUNIT_RUNNER_TEST_STATUS=0
_BASHUNIT_RUNNER_END_STATUS_OUT=0

# Ends the running test without relying on the EXIT trap of its shell. The test
# or set_up can have replaced it, which lost the result and skipped tear_down.
# Called in a subshell of the test, it only ends that subshell.
# Arguments: $1 - the status that the test ended with
function bashunit::runner::end_test() {
  if [ "$BASH_SUBSHELL" = "$_BASHUNIT_STATE_TEST_DEPTH" ]; then
    _BASHUNIT_RUNNER_CLEANING_UP=true
    bashunit::runner::cleanup_on_exit "$1"
  fi
  # A test can mock `exit` as well.
  builtin exit "$1"
}

# Writes the status that the test ended with into the slot. Before Bash 4.2, "${name:?}" ends
# it with the status of the command before it, and with errexit also `source` and `eval` when
# they cannot read a file or a text.
# Arguments: $1 - the status, and in the EXIT trap the last command behind it
function bashunit::runner::end_status_to_slot() {
  _BASHUNIT_RUNNER_END_STATUS_OUT=${1%% *}
  [ "$((BASH_VERSINFO[0] * 100 + BASH_VERSINFO[1]))" -lt 402 ] || return 0
  local errexit=""
  case "$-" in *e*) errexit=e ;; esac
  case "$errexit$1" in
  "0 "*'${'*'?'* | "e0 "*'${'*'?'* | "e0 source "* | "e0 . "* | "e0 eval "*)
    _BASHUNIT_RUNNER_END_STATUS_OUT=1
    ;;
  esac
}

# Runs tear_down and writes the result of the test, once.
#
# An EXIT trap of the test still runs after this and needs its mocks, so they are
# not cleared, and what follows tear_down must bypass them with `builtin` or
# `command`. The shell of the test ends here, and its mocks with it.
function bashunit::runner::cleanup_on_exit() {
  [ "$_BASHUNIT_RUNNER_RESULT_WRITTEN" != true ] || return 0
  local interrupted=false
  if [ -f "$_BASHUNIT_RUNNER_TIMEOUT_MARKER_FILE" ] ||
    [ -f "$_BASHUNIT_RUN_OUTPUT_DIR/interrupted" ]; then
    # A late group TERM must not abort cleanup; the watchdog still bounds it with KILL.
    trap '' TERM
    interrupted=true
  fi

  bashunit::runner::end_status_to_slot "$1"
  local exit_code=$_BASHUNIT_RUNNER_END_STATUS_OUT

  # Disable coverage trap before cleanup to avoid interference
  if [ "${_BASHUNIT_COVERAGE_ON:-0}" = 1 ]; then
    bashunit::coverage::disable_trap
  fi

  set +Ee

  # Settle a bashunit::assert_once marker the test body left open, before
  # tear_down runs its own assertions and before the counters are exported.
  bashunit::assert::once_flush

  # Detect unexpected subshell exit during set_up.
  # When 'source' of a non-existent file fails under set -eE, the ERR trap
  # does not fire. On macOS Bash 3.2, $? is 0 in the EXIT trap; on Linux
  # Bash 5.x, $? is 1. In both cases the hook failure is not recorded.
  # Additionally, the stdout redirect from execute_test_hook leaks into the
  # EXIT trap. Restore stdout from saved FD 5 so export_subshell_context
  # output reaches test_execution_result.
  if [ "${_BASHUNIT_SETUP_COMPLETED:-true}" = false ]; then
    exec 1>&5
    bashunit::runner::print_unfinished_hook_output
    # A skip in set_up ends the test too.
    if [ "$exit_code" -ne 0 ] || [ "$_BASHUNIT_ASSERTIONS_SKIPPED" -eq 0 ]; then
      if [ -z "$_BASHUNIT_TEST_HOOK_FAILURE" ]; then
        bashunit::state::set_test_hook_failure "set_up"
        bashunit::state::set_test_hook_message \
          "${_BASHUNIT_RUNNER_HOOK_OUTPUT_OUT:-Hook 'set_up' called exit with status $exit_code}"
      fi
      if [ "$exit_code" -eq 0 ]; then
        exit_code=1
      fi
    fi
  fi

  local teardown_status=0
  if [ "$_BASHUNIT_RUNNER_TEAR_DOWN_STARTED" = true ]; then
    # tear_down called exit, with its output still redirected.
    exec 1>&5
    bashunit::runner::print_unfinished_hook_output
    if [ "$exit_code" -ne 0 ]; then
      bashunit::state::set_test_hook_failure "tear_down"
      bashunit::state::set_test_hook_message \
        "${_BASHUNIT_RUNNER_HOOK_OUTPUT_OUT:-Hook 'tear_down' called exit with status $exit_code}"
    fi
    teardown_status=$exit_code
    exit_code=$_BASHUNIT_RUNNER_TEST_STATUS
  elif [ "${_BASHUNIT_SETUP_COMPLETED:-true}" != not_started ]; then
    _BASHUNIT_RUNNER_TEAR_DOWN_STARTED=true
    _BASHUNIT_RUNNER_TEST_STATUS=$exit_code
    # All that is left of the failure when tear_down ends the shell as well.
    [ "$exit_code" -eq 0 ] || bashunit::state::leave_failure_marker
    # Don't use || here - it disables ERR trap in the entire call chain
    bashunit::runner::run_tear_down
    teardown_status=$?
  fi
  # Otherwise the runner removes them after this shell has ended.
  if [ "$interrupted" = true ]; then
    bashunit::cleanup_testcase_temp_files
  fi

  if [ "$teardown_status" -ne 0 ]; then
    bashunit::state::set_test_exit_code "$teardown_status"
  else
    bashunit::state::set_test_exit_code "$exit_code"
  fi

  # A command the sandbox blocked fails the test even when the body swallowed
  # its status. The code travels in the payload, which is the only channel a
  # --parallel worker has to the parent.
  if bashunit::sandbox::peek_violation; then
    bashunit::state::set_test_exit_code 127
  fi

  bashunit::state::export_subshell_context
  _BASHUNIT_RUNNER_RESULT_WRITTEN=true
}

function bashunit::runner::record_file_hook_failure() {
  local hook_name="$1"
  local test_file="$2"
  local hook_output="$3"
  local status="$4"
  local render_header="${5:-false}"
  local reason="${6:-}"

  if [ "$render_header" = true ]; then
    bashunit::runner::render_running_file_header "$test_file" true
  fi

  if [ -z "$hook_output$reason" ]; then
    hook_output="Hook '$hook_name' failed with exit code $status"
  fi

  bashunit::state::add_tests_failed
  local error=$reason location="" other_output=$hook_output
  if [ -z "$reason" ]; then
    bashunit::runner::locate_hook_error "$hook_output" "$hook_output" "$test_file" "$hook_name"
    error=$_BASHUNIT_RUNNER_ERROR_TEXT_OUT
    location=$_BASHUNIT_RUNNER_ERROR_LOCATION_OUT
    other_output=$_BASHUNIT_RUNNER_ERROR_OUTPUT_OUT
  fi
  # The first three are no functions, although a test file can define some with that name.
  local label function_location=$test_file
  case "$hook_name" in
  source) label="Cannot load the file" hook_name="" ;;
  worker) label="Cannot finish the file" hook_name="" ;;
  selection) label="Cannot find the test" hook_name="" ;;
  *)
    bashunit::helper::normalize_test_function_name_to_slot "$hook_name"
    label=$_BASHUNIT_HELPER_NORMALIZED_OUT
    bashunit::runner::function_location_to_slot "$hook_name" "$test_file"
    function_location=$_BASHUNIT_RUNNER_FUNCTION_LOCATION_OUT
    ;;
  esac
  # The line of a failed assertion, or else that of an error
  local message="$error${location:+ ($location)}" _BASHUNIT_REPORTS_CURRENT_FAILURE_LINE=$_BASHUNIT_TEST_FAILURE_LINE
  [ -z "$other_output" ] || message="$message"$'\n'"$other_output"
  [ "${location%:*}" != "$test_file" ] || _BASHUNIT_REPORTS_CURRENT_FAILURE_LINE=${location##*:}
  bashunit::reports::add_test_failed "$test_file" "$label" 0 0 "$message"
  bashunit::console_results::print_error_test \
    "$label" "$error" "$other_output" "${location:-$function_location}"
  bashunit::runner::write_failure_result_output \
    "$test_file" "$hook_name" "$_BASHUNIT_CONSOLE_ERROR_OUT" "$other_output" "" "${location:-unknown}"

  return "$status"
}

# Arguments: $1 - a test file that cannot be loaded, $2 - the error
function bashunit::runner::record_load_failure() {
  if bashunit::env::is_list_enabled; then
    bashunit::runner::list_load_failure "$1" "$2"
  else
    bashunit::runner::record_file_hook_failure source "$1" "$2" 1 true
  fi
}

_BASHUNIT_RUNNER_HOOK_FILE=""

# Reuse run-directory paths to avoid temporary-file processes for each hook.
function bashunit::runner::hook_output_path() {
  if ! bashunit::env::ensure_run_output_dir; then
    _BASHUNIT_RUNNER_HOOK_FILE=/dev/null
    return 0
  fi

  local slot="${_BASHUNIT_RUNNER_FILE_SLOT}_${_BASHUNIT_RUNNER_RESULT_ORDINAL}_$1"
  _BASHUNIT_RUNNER_HOOK_FILE="${_BASHUNIT_RUN_OUTPUT_DIR}/hook_${slot}"
}

_BASHUNIT_RUNNER_HOOK_OUTPUT_OUT=""

# Writes what a hook printed into the slot, without the blank lines around it.
# Arguments: $1 - the file with the output
function bashunit::runner::read_hook_output_to_slot() {
  _BASHUNIT_RUNNER_HOOK_OUTPUT_OUT=""
  [ -f "$1" ] || return 0

  local line count=0 lines
  lines=()
  # `read` fails for a last line without a newline, but it has read the line.
  while IFS= read -r line || [ -n "$line" ]; do
    [ -n "$line" ] || [ "$count" -gt 0 ] || continue
    lines[count]=$line
    count=$((count + 1))
  done <"$1"

  # Joined once: appending the lines one by one is slow on Bash 3.
  local IFS=$'\n'
  bashunit::str::trim_newlines_to_slot "${lines[*]-}"
  _BASHUNIT_RUNNER_HOOK_OUTPUT_OUT=$_BASHUNIT_STR_TRIMMED_OUT
}

# Prints what a hook printed that did not return, because it called exit or was stopped.
function bashunit::runner::print_unfinished_hook_output() {
  bashunit::runner::read_hook_output_to_slot "$_BASHUNIT_RUNNER_HOOK_FILE"
  [ -z "$_BASHUNIT_RUNNER_HOOK_OUTPUT_OUT" ] || builtin printf '%s\n' "$_BASHUNIT_RUNNER_HOOK_OUTPUT_OUT"
}

# The subshell level of a hook that runs for the whole file, empty while none runs.
_BASHUNIT_HOOK_DEPTH=""
# Whether the last hook asked to skip, and why.
_BASHUNIT_HOOK_SKIPPED=false
_BASHUNIT_HOOK_SKIP_REASON=""

# Whether this is the process of a <( ) or >( ). Bash before 4.4 does not count it as a
# subshell, so there it is further away from the main shell than $BASH_SUBSHELL says. The hook
# can have changed PATH, or have doubles of commands.
function bashunit::runner::is_process_substitution() {
  if [ "$((BASH_VERSINFO[0] * 100 + BASH_VERSINFO[1]))" -ge 404 ] ||
    { ! bashunit::env::test_fd -p /dev/fd/0 && ! bashunit::env::test_fd -p /dev/fd/1; }; then
    return 1
  fi
  local level=0 pid
  pid=$(exec /bin/sh -c 'echo "$PPID"')
  while [ "${pid:-$$}" != "$$" ]; do
    level=$((level + 1))
    if [ -r "/proc/$pid/stat" ]; then
      IFS=' ' builtin read -r _ _ _ pid _ <"/proc/$pid/stat"
    else
      pid=$("$_BASHUNIT_PS" -o ppid= -p "$pid" 2>/dev/null)
      pid=${pid// /}
    fi
  done
  [ "$level" -gt "$BASH_SUBSHELL" ]
}

# Runs in the ERR trap of a hook. A command that fails ends the function that runs it, then
# the one that called this, and so on up to the hook. In a subshell, it ends that.
# Arguments: $1 - status of the command, $2 - subshell level of the hook
# Returns: the status where the function has to return with it, 0 where it goes on
function bashunit::runner::hook_goes_on() {
  if [ "$BASH_SUBSHELL" != "$2" ] || bashunit::runner::is_process_substitution; then
    exit "$1"
  fi
  # The hook can have set it, and the shell has to survive the functions that return.
  set +e
  case "${FUNCNAME[1]:-}" in
  bashunit::runner::execute_*_hook) ;;
  *) return "$1" ;;
  esac
}

function bashunit::runner::execute_file_hook() {
  local hook_name="$1"
  local test_file="$2"
  local render_header="${3:-false}"

  declare -F "$hook_name" >/dev/null 2>&1 || return 0

  local hook_output status=0 hook_output_file
  bashunit::runner::hook_output_path "$hook_name"
  hook_output_file=$_BASHUNIT_RUNNER_HOOK_FILE

  bashunit::runner::set_location_of "$hook_name" "$test_file"
  bashunit::env::enter_file_code "running $hook_name in" "$test_file" "$hook_output_file" all
  local skipped_before=$_BASHUNIT_ASSERTIONS_SKIPPED
  _BASHUNIT_HOOK_ENDED_BY_SKIP=false _BASHUNIT_TEST_SKIP_REASON="" _BASHUNIT_HOOK_DEPTH=$BASH_SUBSHELL

  # The trap ends the hook at a command that fails. Not -e, which would end the run, and which
  # Bash 3.2 ignores for a file that source does not find. Without a subshell, the variables
  # of the hook stay.
  set -E
  if bashunit::env::is_strict_mode_enabled; then
    set -u
    bashunit::runner::set_reliable_pipefail
  fi
  trap 'bashunit::runner::hook_goes_on $? '"$BASH_SUBSHELL"' || return' ERR

  {
    "$hook_name"
  } >"$hook_output_file" 2>&1
  status=$?
  trap - ERR
  set +Eeu +o pipefail
  # This hook's own trap replaced the file's.
  _BASHUNIT_RUNNER_FILE_ERR_TRAP=""
  _BASHUNIT_HOOK_DEPTH=""
  bashunit::env::leave_file_code
  [ "$_BASHUNIT_HOOK_ENDED_BY_SKIP" != true ] || status=0
  if bashunit::env::file_code_failed_an_assertion && [ "$status" -eq 0 ]; then
    status=1
  fi
  _BASHUNIT_HOOK_SKIPPED=false
  if [ "$_BASHUNIT_ASSERTIONS_SKIPPED" -gt "$skipped_before" ]; then
    # What it skips is counted test by test.
    _BASHUNIT_ASSERTIONS_SKIPPED=$skipped_before
    _BASHUNIT_HOOK_SKIPPED=true _BASHUNIT_HOOK_SKIP_REASON=$_BASHUNIT_TEST_SKIP_REASON
  fi

  bashunit::runner::read_hook_output_to_slot "$hook_output_file"
  hook_output=$_BASHUNIT_RUNNER_HOOK_OUTPUT_OUT

  if [ $status -ne 0 ]; then
    bashunit::runner::record_file_hook_failure "$hook_name" "$test_file" "$hook_output" "$status" "$render_header"
    return $status
  fi

  if [ -n "$hook_output" ] && bashunit::env::is_verbose_enabled; then
    printf "%s\n" "$hook_output"
  fi

  return 0
}

function bashunit::runner::run_set_up() {
  bashunit::internal_log "run_set_up"
  bashunit::runner::execute_test_hook 'set_up'
}

# Whether set_up_before_script skipped the tests of the file.
_BASHUNIT_FILE_SKIPPED=false

function bashunit::runner::run_set_up_before_script() {
  local test_file="$1"
  bashunit::internal_log "run_set_up_before_script"
  _BASHUNIT_FILE_SKIPPED=false

  # From here this shell owes the file's teardown: the hook can acquire something
  # and then fail or be interrupted.
  bashunit::runner::mark_file_teardown_pending "$test_file"

  # Check if hook exists first
  if ! declare -F "set_up_before_script" >/dev/null 2>&1; then
    return 0
  fi

  local start_time
  bashunit::clock::now_to_slot
  start_time=$_BASHUNIT_CLOCK_NOW_OUT

  # Enable coverage trap to attribute lines executed during set_up_before_script
  if [ "${_BASHUNIT_COVERAGE_ON:-0}" = 1 ]; then
    bashunit::coverage::enable_trap
  fi

  # Execute the hook (render_header=false since header is already rendered)
  bashunit::runner::execute_file_hook 'set_up_before_script' "$test_file" false
  local status=$?
  _BASHUNIT_FILE_SKIPPED=$_BASHUNIT_HOOK_SKIPPED
  # The hook can also define the teardown.
  bashunit::runner::mark_file_teardown_pending "$test_file"

  # Disable coverage trap after hook execution
  if [ "${_BASHUNIT_COVERAGE_ON:-0}" = 1 ]; then
    bashunit::coverage::disable_trap
  fi

  local end_time
  bashunit::clock::now_to_slot
  end_time=$_BASHUNIT_CLOCK_NOW_OUT
  local duration_ns=$((end_time - start_time))
  local duration_ms=$((duration_ns / 1000000))

  # Print completion message only if hook succeeded
  if [ $status -eq 0 ]; then
    bashunit::console_results::print_hook_completed "set_up_before_script" "$duration_ms"
  fi

  return $status
}

function bashunit::runner::run_tear_down() {
  bashunit::internal_log "run_tear_down"
  bashunit::runner::execute_test_hook 'tear_down'
}

function bashunit::runner::execute_test_hook() {
  local hook_name="$1"

  declare -F "$hook_name" >/dev/null 2>&1 || return 0

  local hook_output status=0 hook_output_file
  bashunit::runner::hook_output_path "$hook_name"
  hook_output_file=$_BASHUNIT_RUNNER_HOOK_FILE
  local _BASHUNIT_STATE_OUTPUT=$hook_output_file

  # As in execute_file_hook.
  set -E
  if bashunit::env::is_strict_mode_enabled; then
    set -u
    bashunit::runner::set_reliable_pipefail
  fi
  trap 'bashunit::runner::hook_goes_on $? '"$BASH_SUBSHELL"' || return' ERR

  {
    "$hook_name"
  } >"$hook_output_file" 2>&1
  status=$?
  trap - ERR
  set +Eu +o pipefail

  bashunit::runner::read_hook_output_to_slot "$hook_output_file"
  hook_output=$_BASHUNIT_RUNNER_HOOK_OUTPUT_OUT

  if [ $status -ne 0 ]; then
    local message="$hook_output"
    if [ -n "$hook_output" ]; then
      printf "%s\n" "$hook_output"
    else
      message="Hook '$hook_name' failed with exit code $status"
      printf "%s\n" "$message" >&2
    fi
    bashunit::runner::record_test_hook_failure "$hook_name" "$message" "$status"
    return "$status"
  fi

  if [ -n "$hook_output" ]; then
    printf "%s\n" "$hook_output"
  fi

  return 0
}

function bashunit::runner::record_test_hook_failure() {
  local hook_name="$1"
  local hook_message="$2"
  local status="$3"

  if [ -n "$_BASHUNIT_TEST_HOOK_FAILURE" ]; then
    return "$status"
  fi

  bashunit::state::set_test_hook_failure "$hook_name"
  bashunit::state::set_test_hook_message "$hook_message"

  return "$status"
}

# File teardown stays pending until its dispatcher finishes or is interrupted.
_BASHUNIT_FILE_TEARDOWN_PENDING=""
_BASHUNIT_STOP_REQUESTED=false

##
# Records that $1's file teardown is still owed by this shell.
#
# Gated on the file declaring the hook, not on setup having run: with no hook
# declared run_tear_down_after_script prints a blank line, which is console
# decoration belonging to the normal path. Emitting it from the halt path would
# change the output of every halted run that defines no teardown.
# Arguments: $1 - the test file
##
function bashunit::runner::mark_file_teardown_pending() {
  if declare -F tear_down_after_script >/dev/null 2>&1; then
    _BASHUNIT_FILE_TEARDOWN_PENDING="$1"
  fi
}

##
# Runs the file teardown this shell still owes, if any, and clears the debt.
#
# For the paths that leave the test loop without reaching its own teardown call.
# The debt is cleared before the hook runs, so a hook that re-enters this path
# cannot run twice.
##
function bashunit::runner::run_pending_file_teardown() {
  local test_file="$_BASHUNIT_FILE_TEARDOWN_PENDING"
  [ -n "$test_file" ] || return 0

  _BASHUNIT_FILE_TEARDOWN_PENDING=""
  bashunit::runner::run_tear_down_after_script "$test_file"
}

# The same for a signal handler. The hook still finds what the file has started, such as a
# server that it stops. What is there after two seconds stops anyway: the hook can wait for it,
# and a second Ctrl-C ends this shell at once.
function bashunit::runner::run_interrupted_file_teardown() {
  [ -n "$_BASHUNIT_FILE_TEARDOWN_PENDING" ] || return 0
  local started guard_pid exit_depth=$_BASHUNIT_ENV_EXIT_DEPTH
  started=$(jobs -pr)
  # As in stop_test_processes.
  _BASHUNIT_ENV_EXIT_DEPTH=none
  # Its own process group keeps Ctrl-C away from the guard.
  set -m
  (
    exec 3>&- 5>&-
    "$_BASHUNIT_SLEEP" 2
    bashunit::runner::signal_test_processes TERM tree "$started"
  ) </dev/null >/dev/null 2>&1 &
  guard_pid=$!
  set +m
  _BASHUNIT_ENV_EXIT_DEPTH=$exit_depth
  # A `wait` in the hook is not for the guard.
  disown "$guard_pid" 2>/dev/null || true
  # Not `|| true`: the hook would go on after a command that fails.
  bashunit::runner::run_pending_file_teardown
  builtin kill -TERM -"$guard_pid" 2>/dev/null || true
}

_BASHUNIT_FILE_TEARDOWN_RUNNING=false
_BASHUNIT_AFTER_FILE_TEARDOWN=""

# For signal handlers: a file teardown that is already running finishes first and
# then calls the handler again. Starting it over would repeat its first commands.
# Returns 1 when none is running.
# Arguments: $1 - the handler, with its arguments
function bashunit::runner::defer_until_file_teardown_ends() {
  [ "$_BASHUNIT_FILE_TEARDOWN_RUNNING" = true ] || return 1
  _BASHUNIT_AFTER_FILE_TEARDOWN=$1
}

# The process groups of the tests this worker still has in flight, empty when it
# has none. Written by call_test_functions as it dispatches, read by the handler
# below, which is the only frame that can reach them.
_BASHUNIT_WORKER_TEST_PIDS=""
# The test functions that got a worker, by the ordinal of their result.
_BASHUNIT_WORKER_TEST_FNS=()

_BASHUNIT_FILE_WORKER_END_MARKER=""

# The last step of a file worker. Without the marker, the main process reports the
# worker as killed.
# Arguments: $1 - the status of the file teardown
function bashunit::runner::end_file_worker() {
  bashunit::runner::publish_file_hook_failure "$1"
  : >"$_BASHUNIT_FILE_WORKER_END_MARKER"
}

# Exit handler of a file worker. A file teardown that calls `exit` ends the
# worker before it can publish a status, so record the hook as failed here.
function bashunit::runner::fail_ended_file_hook() {
  bashunit::env::recover_from_file_code || return 0

  local test_file=$_BASHUNIT_ENV_FILE_CODE_FILE
  local output=$_BASHUNIT_ENV_FILE_CODE_OUTPUT_OUT
  bashunit::env::leave_file_code

  bashunit::runner::record_file_hook_failure 'tear_down_after_script' "$test_file" "$output" 1 false \
    "The hook, or a script it sources, called 'exit'."
  bashunit::runner::end_file_worker 1
}

# Arguments: $1 - the file that exists when this worker has reported everything
function bashunit::runner::set_file_worker_traps() {
  _BASHUNIT_FILE_WORKER_END_MARKER=$1
  # shellcheck disable=SC2064
  trap "bashunit::runner::is_signal_of_parent $BASH_SUBSHELL || bashunit::runner::cleanup_worker_on_signal" TERM
  bashunit::env::own_exit_trap
  trap 'bashunit::env::on_own_exit bashunit::runner::fail_ended_file_hook' EXIT
}

# Bash 3.2 copies a signal that has just come into the subshell that it starts, and runs the
# handler there, too. The shell that set the handler does the work, so the copy does nothing.
# Arguments: $1 - BASH_SUBSHELL of the shell that set the handler
function bashunit::runner::is_signal_of_parent() {
  [ "$BASH_SUBSHELL" != "$1" ] || bashunit::runner::is_process_substitution
}

# The file workers that this shell has started, for the handler below.
_BASHUNIT_FILE_WORKER_PIDS=""
# While a worker starts, `$!` from before it, with a mark in front.
_BASHUNIT_FILE_WORKER_STARTING=""

# A signal can come after a worker has started and before its number is noted. The worker
# then has the teardown of the file, and this shell must not run it as well.
function bashunit::runner::note_starting_file_worker() {
  if [ -n "$_BASHUNIT_FILE_WORKER_STARTING" ] && [ "$_BASHUNIT_FILE_WORKER_STARTING" != "before:$!" ]; then
    _BASHUNIT_FILE_WORKER_PIDS="$_BASHUNIT_FILE_WORKER_PIDS $!" _BASHUNIT_FILE_TEARDOWN_PENDING=""
  fi
  _BASHUNIT_FILE_WORKER_STARTING=""
}

# Stops them, and waits until each one has run the teardown of its file. `jobs` leaves out
# those that have ended, because the system can have given their number to another process.
function bashunit::runner::stop_file_workers() {
  local IFS=$' \t\n' pid running=""
  bashunit::runner::note_starting_file_worker
  for pid in $(jobs -pr); do
    case " $_BASHUNIT_FILE_WORKER_PIDS " in *" $pid "*) running="$running $pid" ;; esac
  done
  bashunit::runner::signal_test_processes TERM tree "$running"
  for pid in $running; do
    bashunit::runner::wait_in_handler "$pid"
  done
}

# File workers receive TERM because background jobs may inherit ignored SIGINT.
function bashunit::runner::cleanup_worker_on_signal() {
  trap - TERM
  if bashunit::runner::defer_until_file_teardown_ends bashunit::runner::cleanup_worker_on_signal; then
    return 0
  fi
  trap - EXIT
  bashunit::runner::stop_active_test
  bashunit::runner::stop_test_processes tree "$_BASHUNIT_WORKER_TEST_PIDS"
  # Not `|| true`: the hook would go on after a command that fails.
  bashunit::runner::run_pending_file_teardown
  exit 143
}

function bashunit::runner::run_tear_down_after_script() {
  local test_file="$1"
  bashunit::internal_log "run_tear_down_after_script"

  # Check if hook exists first
  if ! declare -F "tear_down_after_script" >/dev/null 2>&1; then
    # JSON and JUnit write one final document, so console blank lines must not
    # precede them. TAP streams per line and retains its snapshot spacing.
    if ! bashunit::env::is_simple_output_enabled &&
      ! bashunit::env::is_failures_only_enabled &&
      ! bashunit::env::is_no_progress_enabled &&
      ! bashunit::env::is_json_output_enabled &&
      ! bashunit::env::is_junit_output_enabled &&
      ! bashunit::parallel::is_enabled; then
      echo ""
    fi
    return 0
  fi

  local start_time
  bashunit::clock::now_to_slot
  start_time=$_BASHUNIT_CLOCK_NOW_OUT

  # Enable coverage trap to attribute lines executed during tear_down_after_script
  if [ "${_BASHUNIT_COVERAGE_ON:-0}" = 1 ]; then
    bashunit::coverage::enable_trap
  fi

  # A worker has job control on for its tests. With it, Bash can print a line for a process
  # that the hook stops.
  set +m

  # Execute the hook
  _BASHUNIT_FILE_TEARDOWN_RUNNING=true
  bashunit::runner::execute_file_hook 'tear_down_after_script' "$test_file"
  local status=$?
  # In this order: a signal between the two must not find the teardown still owed.
  _BASHUNIT_FILE_TEARDOWN_PENDING=""
  _BASHUNIT_FILE_TEARDOWN_RUNNING=false
  if [ -n "$_BASHUNIT_AFTER_FILE_TEARDOWN" ]; then
    eval "$_BASHUNIT_AFTER_FILE_TEARDOWN"
  fi

  # Disable coverage trap after hook execution
  if [ "${_BASHUNIT_COVERAGE_ON:-0}" = 1 ]; then
    bashunit::coverage::disable_trap
  fi

  local end_time
  bashunit::clock::now_to_slot
  end_time=$_BASHUNIT_CLOCK_NOW_OUT
  local duration_ns=$((end_time - start_time))
  local duration_ms=$((duration_ns / 1000000))

  # Print completion message only if hook succeeded
  if [ $status -eq 0 ]; then
    bashunit::console_results::print_hook_completed "tear_down_after_script" "$duration_ms"
  fi

  # Add blank line after tear_down output.
  #
  # Same guards as the early-return path above, json and junit included: this
  # line is console decoration, and under `--output` it landed on stdout ahead
  # of the document. XML wants its declaration at byte 0, so an ordinary
  # tear_down_after_script -- the hook did not have to fail -- was enough to
  # make the report malformed. JSON tolerates leading whitespace, which is why
  # only the XML showed it. tap is still excluded on purpose: it streams line
  # by line, so a blank line between files is valid there.
  if ! bashunit::env::is_simple_output_enabled &&
    ! bashunit::env::is_failures_only_enabled &&
    ! bashunit::env::is_no_progress_enabled &&
    ! bashunit::env::is_json_output_enabled &&
    ! bashunit::env::is_junit_output_enabled &&
    ! bashunit::parallel::is_enabled; then
    echo ""
  fi

  return $status
}

# Unset processed test functions so subsequent test captures do not fork an
# ever-growing shell. Parallel workers already hold their own copies, making
# this safe after dispatch. Argument is the selected function-name list.
function bashunit::runner::clean_script_test_functions() {
  local IFS=$' \t\n'
  local fn
  for fn in $1; do
    unset -f "$fn" 2>/dev/null || true
  done
}

function bashunit::runner::clean_file_hooks_and_doubles() {
  bashunit::internal_log "clean_file_hooks_and_doubles"
  # Before the hooks, because the end of the double of a hook brings that hook back.
  bashunit::doubles::end_test_file
  bashunit::helper::unset_if_exists 'set_up'
  bashunit::helper::unset_if_exists 'tear_down'
  bashunit::helper::unset_if_exists 'set_up_before_script'
  bashunit::helper::unset_if_exists 'tear_down_after_script'
}
