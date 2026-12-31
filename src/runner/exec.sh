#!/usr/bin/env bash

_BASHUNIT_RUNNER_ORDERED_FNS_OUT=""

# Share test order with --list through _BASHUNIT_RUNNER_ORDERED_FNS_OUT.
# Mix the random seed with a stable path checksum so files have distinct,
# reproducible orders. Arguments are script path and selected function names.
function bashunit::runner::order_functions_for_script() {
  local script="$1"
  local fns="$2"
  local IFS=$' \t\n'

  local -a ordered=()
  local fn
  for fn in $fns; do
    [ -z "$fn" ] && continue
    ordered[${#ordered[@]}]="$fn"
  done

  if bashunit::env::is_defects_order_enabled && [ "${#ordered[@]}" -gt 1 ]; then
    local -a _defect_fns=()
    local _defect_fn
    for _defect_fn in $(bashunit::rerun::order_functions "$script" "${ordered[*]+${ordered[*]}}"); do
      _defect_fns[${#_defect_fns[@]}]=$_defect_fn
    done
    ordered=("${_defect_fns[@]+"${_defect_fns[@]}"}")
  fi

  if bashunit::env::is_random_order_enabled && [ "${#ordered[@]}" -gt 1 ]; then
    local _base _crc _fn_seed
    _base=$(bashunit::env::seed)
    _crc=$(printf '%s' "$script" | bashunit::dependencies::run cksum | bashunit::dependencies::run cut -d' ' -f1)
    _fn_seed=$(((_base + _crc) & 2147483647))
    local -a _shuffled_fns=()
    local _sfn
    # No `< <(...)`, which leaves a descriptor open for each file on Bash 3.
    while IFS= read -r _sfn; do
      [ -n "$_sfn" ] && _shuffled_fns[${#_shuffled_fns[@]}]=$_sfn
    done <<<"$(printf '%s\n' "${ordered[@]+"${ordered[@]}"}" | bashunit::math::shuffle "$_fn_seed")"
    ordered=("${_shuffled_fns[@]+"${_shuffled_fns[@]}"}")
  fi

  _BASHUNIT_RUNNER_ORDERED_FNS_OUT="${ordered[*]+${ordered[*]}}"
}

# Whether the data provider of the test asked to skip it, and why.
_BASHUNIT_PROVIDER_SKIPPED=false
_BASHUNIT_PROVIDER_SKIP_REASON=""
# The text of its failed assertions.
_BASHUNIT_PROVIDER_FAILURES=""

# Runs the data provider _BASHUNIT_PROVIDER_FN_OUT as a subshell of a hook, so its assertions
# and skips leave their results.
# Arguments: $1 - the file for its output, $2 - the file for its errors
# Returns: 1 when an assertion in it failed
function bashunit::runner::run_provider() {
  local _BASHUNIT_ASSERTIONS_PASSED=0 _BASHUNIT_ASSERTIONS_FAILED=0 _BASHUNIT_ASSERTIONS_SKIPPED=0
  local _BASHUNIT_ASSERTIONS_INCOMPLETE=0 _BASHUNIT_ASSERTIONS_SNAPSHOT=0 _BASHUNIT_ASSERTION_FAILED_IN_TEST=0
  local _BASHUNIT_STATE_OUTPUT=$1 _BASHUNIT_STATE_STDOUT="" _BASHUNIT_HOOK_DEPTH=$BASH_SUBSHELL
  local _BASHUNIT_TEST_OUTPUT="" _BASHUNIT_TEST_SKIP_REASON=""
  bashunit::state::set_test_row
  bashunit::state::expect_subshells "$1.subshells"
  (bashunit::helper::execute_function_if_exists "$_BASHUNIT_PROVIDER_FN_OUT") >"$1" 2>"$2"
  bashunit::state::collect_from_subshells
  if [ "$_BASHUNIT_ASSERTIONS_SKIPPED" -gt 0 ]; then
    _BASHUNIT_PROVIDER_SKIPPED=true _BASHUNIT_PROVIDER_SKIP_REASON=$_BASHUNIT_TEST_SKIP_REASON
  fi
  bashunit::state::failures_to_slot "$_BASHUNIT_TEST_OUTPUT"
  _BASHUNIT_PROVIDER_FAILURES=$_BASHUNIT_STATE_FAILURES_OUT
  [ "$_BASHUNIT_ASSERTIONS_FAILED" -eq 0 ]
}

# Runs the data provider _BASHUNIT_PROVIDER_FN_OUT. Fills provider_data and
# provider_data_count of the caller, or returns 1 after it reported why the test cannot
# run.
# Arguments: $1 - test file, $2 - function
function bashunit::runner::read_provider_rows() {
  bashunit::env::ensure_run_output_dir || true
  local provider=$_BASHUNIT_PROVIDER_FN_OUT reason="" location="" output="" errors=""
  local err_file="$_BASHUNIT_RUN_OUTPUT_DIR/provider_err_$_BASHUNIT_RUNNER_FILE_SLOT"
  # A file, because a $( ) would wait for a server that the provider starts.
  local rows_file="$_BASHUNIT_RUN_OUTPUT_DIR/provider_rows_${_BASHUNIT_RUNNER_FILE_SLOT}_$_test_ordinal"
  bashunit::runner::set_location_of "$provider" "$1"
  if ! bashunit::runner::run_provider "$rows_file" "$err_file"; then
    bashunit::runner::function_location_to_slot "$provider" "$1"
    location=$_BASHUNIT_RUNNER_FUNCTION_LOCATION_OUT
    [ -z "$_BASHUNIT_TEST_FAILURE_LINE" ] || location=$1:$_BASHUNIT_TEST_FAILURE_LINE
    reason="data provider '$provider' failed: an assertion in it failed"
    output=$_BASHUNIT_PROVIDER_FAILURES
  elif [ "$_BASHUNIT_PROVIDER_SKIPPED" = true ]; then
    return 0
  elif [ -s "$err_file" ]; then
    bashunit::runner::drop_readonly_errors_to_slot "$(<"$err_file")" "$1"
    errors=$_BASHUNIT_RUNNER_LOAD_OUTPUT_OUT
  fi

  # The rows can be incomplete after an error of the shell, such as a missing command.
  if [ -n "$errors" ] && bashunit::runner::has_error "$errors"; then
    bashunit::runner::locate_hook_error "$errors" "$errors" "$1" source
    reason="data provider '$provider' failed: $_BASHUNIT_RUNNER_ERROR_TEXT_OUT"
    location=$_BASHUNIT_RUNNER_ERROR_LOCATION_OUT
    output=$_BASHUNIT_RUNNER_ERROR_OUTPUT_OUT
  elif [ -z "$reason" ]; then
    [ -z "$errors" ] || printf '%s\n' "$errors" >&2
    bashunit::helper::split_provider_rows "$(<"$rows_file")"
    # Without a row, no test runs, so this must not go unnoticed.
    [ "$provider_data_count" -eq 0 ] || return 0
    bashunit::runner::unusable_provider_to_slot "$provider"
    reason=$_BASHUNIT_RUNNER_UNUSABLE_PROVIDER_OUT
  fi

  # A number of its own, as for a test, so that no worker has the same .result file.
  _test_ordinal=$((_test_ordinal + 1))
  _BASHUNIT_RUNNER_RESULT_ORDINAL=$_test_ordinal
  bashunit::runner::report_provider_error "$1" "$2" "$reason" "$location" "$output"
  return 1
}

_BASHUNIT_RUNNER_UNUSABLE_PROVIDER_OUT=""

# Says why a provider has no data: it does not exist, or it printed nothing.
# Arguments: $1 - provider
function bashunit::runner::unusable_provider_to_slot() {
  if bashunit::helper::is_function "$1"; then
    _BASHUNIT_RUNNER_UNUSABLE_PROVIDER_OUT="data provider '$1' produced no data, so the test never ran"
    return
  fi
  local closest
  closest=$(bashunit::suggest::closest_function "$1")
  [ -z "$closest" ] || closest=". Did you mean '$closest'?"
  _BASHUNIT_RUNNER_UNUSABLE_PROVIDER_OUT="data provider '$1' is not defined, so the test never ran$closest"
}

# Arguments: $1 - test file, $2 - function, $3 - reason, $4 - the place of the error, if
#            it is known, $5 - what the provider printed besides
function bashunit::runner::report_provider_error() {
  local test_file="$1"
  local fn_name="$2"
  local reason="$3"
  local location=${4:-}
  local other_output=${5:-}
  local message="$reason${location:+ ($location)}"
  [ -z "$other_output" ] || message="$message"$'\n'"$other_output"
  local _BASHUNIT_REPORTS_CURRENT_FUNCTION="$fn_name" _BASHUNIT_REPORTS_CURRENT_FAILURE_LINE=""
  [ "${location%:*}" != "$test_file" ] || _BASHUNIT_REPORTS_CURRENT_FAILURE_LINE=${location##*:}

  bashunit::state::add_tests_failed
  bashunit::helper::normalize_test_function_name_to_slot "$fn_name"
  local label=$_BASHUNIT_HELPER_NORMALIZED_OUT
  bashunit::runner::function_location_to_slot "$fn_name" "$test_file"
  bashunit::console_results::print_error_test "$label" "$reason" "$other_output" \
    "${location:-$_BASHUNIT_RUNNER_FUNCTION_LOCATION_OUT}"
  bashunit::reports::add_test_failed "$test_file" "$label" 0 0 "$message"
  bashunit::runner::write_failure_result_output "$test_file" "$fn_name" "$_BASHUNIT_CONSOLE_ERROR_OUT" \
    "$other_output" "$fn_name" "${location:-unknown}"

  # In a parallel run, the counters of this shell are lost. Only a .result file counts.
  bashunit::runner::publish_failure 1 "$_BASHUNIT_RUNNER_RESULT_ORDINAL"
}

function bashunit::runner::run_test_parallel() {
  _BASHUNIT_REPORTS_RECORD_SCOPE=worker
  bashunit::runner::run_test "$@"
}

# Runs one test, in a worker of its own when $1 is true. No locals: the test would
# see them.
# Arguments: $1 - true or false, then the arguments of run_test
function bashunit::runner::dispatch_test() {
  if [ "$1" != true ]; then
    shift
    bashunit::runner::run_test "$@"
    return
  fi
  shift
  bashunit::runner::wait_for_job_slot
  _BASHUNIT_WORKER_TEST_FNS[_BASHUNIT_RUNNER_RESULT_ORDINAL]=$2
  bashunit::runner::run_test_parallel "$@" &
  _BASHUNIT_WORKER_TEST_PIDS="$_BASHUNIT_WORKER_TEST_PIDS $!"
}

# Every worker stores a result, so one without was killed.
# Arguments: $1 - the test file whose workers have ended
function bashunit::runner::report_killed_test_workers() {
  local test_file=$1 ordinal
  bashunit::runner::parallel_suite_dir_to_slot
  for ordinal in ${_BASHUNIT_WORKER_TEST_FNS[@]+"${!_BASHUNIT_WORKER_TEST_FNS[@]}"}; do
    if [ ! -s "$_BASHUNIT_RUNNER_SUITE_DIR_OUT/$ordinal.result" ]; then
      _BASHUNIT_RUNNER_RESULT_ORDINAL=$ordinal
      bashunit::rerun::record "$test_file" "${_BASHUNIT_WORKER_TEST_FNS[ordinal]}"
      bashunit::runner::report_provider_error "$test_file" "${_BASHUNIT_WORKER_TEST_FNS[ordinal]}" \
        "The process that ran this test was killed. One reason is that the system ran out of memory."
      bashunit::runner::halt_if_stop_on_failure
    fi
  done
}

# Runs the test functions of a file, in a parallel run with one worker for each.
# Arguments: $1 script path, $2 space-separated test function names, never empty
function bashunit::runner::call_test_functions() {
  local script="$1"
  local cached_functions="${2:-}"
  local IFS=$' \t\n'
  local -a functions_to_run=()
  local functions_to_run_count=0

  bashunit::runner::order_functions_for_script "$script" "$cached_functions"
  local _ofn
  for _ofn in $_BASHUNIT_RUNNER_ORDERED_FNS_OUT; do
    functions_to_run[functions_to_run_count]="$_ofn"
    functions_to_run_count=$((functions_to_run_count + 1))
  done

  if [ "$functions_to_run_count" -le 0 ]; then
    return
  fi

  # In a parallel run, this is a subshell, and what it sets does not reach the summary.

  local -a provider_data=()
  local provider_data_count=0
  local -a parsed_data=()
  local parsed_data_count=0
  local provider_arg_file=""
  local _test_ordinal=0

  # Reads the providers, the annotations and the option against parallel tests, once per file.
  bashunit::helper::build_provider_map "$script"
  # Before the first test. The caller still runs the teardown of the file.
  if ! bashunit::helper::annotations_validate "$script"; then
    # Here, because the caller only gets the status.
    bashunit::runner::report_annotation_abort "$script" "${functions_to_run[*]}"
    return 1
  fi

  local in_workers=false
  if bashunit::parallel::is_enabled && [ "$_BASHUNIT_PROVIDER_MAP_NO_PARALLEL" != true ]; then
    in_workers=true
  fi

  # The signal handler of the worker kills the groups in this list. A number from the last file
  # can belong to another process by now.
  _BASHUNIT_WORKER_TEST_PIDS=""
  _BASHUNIT_WORKER_TEST_FNS=()

  # Before the workers start, or each of them would run mkdir.
  if [ "$in_workers" = true ]; then
    bashunit::runner::parallel_suite_dir_to_slot
    bashunit::dependencies::run mkdir -p "$_BASHUNIT_RUNNER_SUITE_DIR_OUT" 2>/dev/null || true
  fi

  for fn_name in "${functions_to_run[@]+"${functions_to_run[@]}"}"; do
    if [ "$_BASHUNIT_STOP_REQUESTED" = true ] ||
      { bashunit::parallel::is_enabled && bashunit::parallel::must_stop_on_failure; }; then
      break
    fi

    bashunit::helper::provider_for_function "$fn_name"
    _BASHUNIT_PROVIDER_SKIPPED=false
    if [ -n "$_BASHUNIT_PROVIDER_FN_OUT" ] && ! bashunit::runner::is_skipped "$fn_name" &&
      ! bashunit::runner::read_provider_rows "$script" "$fn_name"; then
      unset -v fn_name
      continue
    fi
    if [ -z "$_BASHUNIT_PROVIDER_FN_OUT" ] || bashunit::runner::is_skipped "$fn_name"; then
      _test_ordinal=$((_test_ordinal + 1))
      _BASHUNIT_RUNNER_RESULT_ORDINAL=$_test_ordinal
      bashunit::runner::dispatch_test "$in_workers" "$script" "$fn_name"
      unset -v fn_name
      continue
    fi

    local data provider_row=0
    for data in "${provider_data[@]+"${provider_data[@]}"}"; do
      if [ "$_BASHUNIT_STOP_REQUESTED" = true ]; then
        break
      fi
      provider_row=$((provider_row + 1))
      parsed_data=()
      parsed_data_count=0
      local transport_error="" parse_error=false
      if ! bashunit::env::ensure_run_output_dir; then
        transport_error="argument storage could not be created"
      elif [ -z "$provider_arg_file" ] || [ ! -f "$provider_arg_file" ]; then
        local provider_arg_dir="$_BASHUNIT_RUN_OUTPUT_DIR"
        case "$provider_arg_dir" in
        /*) ;;
        *) provider_arg_dir="$BASHUNIT_WORKING_DIR/$provider_arg_dir" ;;
        esac
        provider_arg_file="$("$MKTEMP" "$provider_arg_dir/provider-args.XXXXXXX")" ||
          transport_error="argument storage could not be created"
      fi
      local line
      # In a subshell, because the row can have code.
      if [ -z "$transport_error" ]; then
        # Bash 3 does not invert a compound command's redirect failure with `!`.
        if (bashunit::runner::parse_data_provider_args "$data" nul) >"$provider_arg_file"; then
          if {
            while IFS= read -r -d '' line; do
              parsed_data[parsed_data_count]="${line%_}"
              parsed_data_count=$((parsed_data_count + 1))
            done
          } <"$provider_arg_file"; then
            :
          else
            transport_error="arguments could not be read"
          fi
        else
          if [ "$?" -eq 2 ]; then
            parse_error=true
            transport_error="row $provider_row could not be parsed: $data"
          else
            transport_error="arguments could not be written"
          fi
        fi
      fi
      if [ -n "$transport_error" ]; then
        _test_ordinal=$((_test_ordinal + 1))
        _BASHUNIT_RUNNER_RESULT_ORDINAL=$_test_ordinal
        bashunit::runner::report_provider_error \
          "$script" "$fn_name" "data provider '$_BASHUNIT_PROVIDER_FN_OUT' $transport_error"
        if [ "$parse_error" = true ]; then
          bashunit::runner::halt_if_stop_on_failure
          if bashunit::env::is_stop_on_failure_enabled; then
            break
          fi
          continue
        fi
        break
      fi
      _test_ordinal=$((_test_ordinal + 1))
      _BASHUNIT_RUNNER_RESULT_ORDINAL=$_test_ordinal
      bashunit::runner::dispatch_test "$in_workers" "$script" "$fn_name" ${parsed_data+"${parsed_data[@]}"}
    done
    unset -v fn_name
  done

  if [ "$in_workers" = true ]; then
    wait
    bashunit::runner::report_killed_test_workers "$script"
  fi
}

_BASHUNIT_RUNNER_SKIP_REASON_OUT=""

# Whether a test is skipped before it runs: by its annotation, its data provider, or the hook
# of its file. Writes the reason into the slot.
# Arguments: $1 - the test function
function bashunit::runner::is_skipped() {
  bashunit::helper::annotations_for_function "$1"
  _BASHUNIT_RUNNER_SKIP_REASON_OUT=$_BASHUNIT_ANNOT_REASON_OUT
  [ "$_BASHUNIT_ANNOT_SKIP_OUT" != true ] || return 0
  _BASHUNIT_RUNNER_SKIP_REASON_OUT=$_BASHUNIT_PROVIDER_SKIP_REASON
  [ "$_BASHUNIT_PROVIDER_SKIPPED" != true ] || return 0
  _BASHUNIT_RUNNER_SKIP_REASON_OUT=$_BASHUNIT_HOOK_SKIP_REASON
  [ "$_BASHUNIT_FILE_SKIPPED" = true ]
}

_BASHUNIT_RUNNER_EXEC_OUT=""
_BASHUNIT_RUNNER_ACTIVE_TEST_PID=""
_BASHUNIT_RUNNER_ACTIVE_TEST_KIND=tree
_BASHUNIT_RUNNER_ACTIVE_WATCHDOG_PID=""
_BASHUNIT_RUNNER_PROCESS_TREE_OUT=""
_BASHUNIT_RUNNER_TIMED_OUT="false"
_BASHUNIT_RUNNER_TIMEOUT_MARKER_FILE=""
# The timeout in force for the test being run: the run-wide setting unless a
# `# @timeout` annotation overrides it.
_BASHUNIT_RUNNER_TIMEOUT_SECS=0

# Runs a test in the subshell of the caller: set_up, the shell mode and the test function. The
# EXIT trap runs tear_down and prints the result behind the output of the test.
# Arguments: $1 function name, $@ test args
function bashunit::runner::execute_test_body() {
  _BASHUNIT_TEST_FAILURE_LINE="" _BASHUNIT_TEST_SKIP_REASON="" _BASHUNIT_TEST_TODO_REASON=""
  _BASHUNIT_ASSERT_USAGE_MARKED=false
  local fn_name=$1
  shift

  # Descriptor 5 is the output of the test. When a hook ends the shell, its redirect still holds
  # in the EXIT trap, and the result would be lost.
  exec 5>&1
  _BASHUNIT_STATE_OUTPUT="test"
  # Mark cleanup entry with the exit status before a delayed TERM can run. On Bash 3.0 and
  # 3.1, only the first words of the trap still see the last command of the test.
  _BASHUNIT_RUNNER_CLEANING_UP=false
  _BASHUNIT_RUNNER_TEAR_DOWN_STARTED=false
  _BASHUNIT_RUNNER_RESULT_WRITTEN=false
  _BASHUNIT_SETUP_COMPLETED=not_started
  _BASHUNIT_STATE_TEST_DEPTH=$BASH_SUBSHELL
  bashunit::state::expect_subshells "$_BASHUNIT_STATE_FAILURE_MARKER.subshells"
  bashunit::env::own_exit_trap
  # shellcheck disable=SC2154 # assigned inside the trap body, read by cleanup_on_exit (runner/hooks.sh)
  trap 'for exit_code in "$? $BASH_COMMAND"; do _BASHUNIT_RUNNER_CLEANING_UP=true; break; done
    bashunit::env::on_own_exit bashunit::runner::cleanup_on_exit "$exit_code"' EXIT
  # SIGTERM ends the test like anything else, so tear_down runs after a timeout too. The watchdog
  # kills the group if that takes too long.
  # On Bash 3, only the first words of the trap still see the command that was running.
  trap 'for _BASHUNIT_RUNNER_STOPPED_COMMAND in "$BASH_COMMAND"; do break; done
    bashunit::runner::note_stopped_command
    if [ "$_BASHUNIT_RUNNER_CLEANING_UP" != true ] ||
      { [ ! -f "$_BASHUNIT_RUN_OUTPUT_DIR/interrupted" ] &&
        [ ! -f "$_BASHUNIT_RUNNER_TIMEOUT_MARKER_FILE" ]; }; then
      bashunit::runner::end_test 143
    fi' TERM
  if [ -n "$_BASHUNIT_RUNNER_FILE_ERR_TRAP" ]; then
    set -E
    eval "$_BASHUNIT_RUNNER_FILE_ERR_TRAP"
  fi
  bashunit::state::initialize_assertions_count

  if bashunit::env::is_login_shell_enabled; then
    bashunit::runner::source_login_shell_profiles
    bashunit::dependencies::remember_path
  fi

  # Before set_up, which counts as well.
  if [ "${_BASHUNIT_COVERAGE_ON:-0}" = 1 ]; then
    bashunit::coverage::enable_trap
  fi

  # Here, so that a skipped test is reported like one with bashunit::skip, and without set_up.
  # Before _BASHUNIT_SETUP_COMPLETED=false, which would make it a failed hook.
  if bashunit::runner::is_skipped "$fn_name"; then
    bashunit::helper::normalize_test_function_name_to_slot "$fn_name"
    bashunit::skip::__mark_with_label "$_BASHUNIT_HELPER_NORMALIZED_OUT" "$_BASHUNIT_RUNNER_SKIP_REASON_OUT"
    exit 0
  fi

  # Before set_up, which must not call blocked commands either.
  bashunit::sandbox::activate

  # Without `||`, which turns errexit off in the hook.
  _BASHUNIT_SETUP_COMPLETED=false

  local setup_exit_code=0
  bashunit::runner::run_set_up
  setup_exit_code=$?
  _BASHUNIT_SETUP_COMPLETED=true
  if [ $setup_exit_code -ne 0 ] || [ "$_BASHUNIT_ASSERTIONS_SKIPPED" -gt 0 ]; then
    bashunit::runner::end_test "$setup_exit_code"
  fi

  bashunit::runner::set_shell_mode

  "$fn_name" "$@" 2>&1
  bashunit::runner::end_test $?
}

# Reads the output of a test into _BASHUNIT_RUNNER_EXEC_OUT, without its NUL characters.
# Arguments: $1 - file descriptor
function bashunit::runner::read_output() {
  [ "$_BASHUNIT_BASH_READ_JOINS_LINES" = false ] || local LC_ALL=C
  local chunk=""
  while IFS= read -r -d '' -u "$1" chunk; do
    _BASHUNIT_RUNNER_EXEC_OUT="$_BASHUNIT_RUNNER_EXEC_OUT$chunk"
  done
  _BASHUNIT_RUNNER_EXEC_OUT="$_BASHUNIT_RUNNER_EXEC_OUT$chunk"
}

# Waiting on a background body lets the runner handle signals before that body returns.
function bashunit::runner::run_without_timeout() {
  _BASHUNIT_RUNNER_EXEC_OUT=""
  local out_file="$_BASHUNIT_RUN_OUTPUT_DIR/sequential-test-output_$_BASHUNIT_REPORTS_FILE_ORDINAL"
  if [ ! -d "$_BASHUNIT_RUN_OUTPUT_DIR" ] && ! bashunit::env::ensure_run_output_dir; then
    bashunit::runner::capture_failure_to_slot 'Failed to capture test output: run directory is unavailable.'
    return 1
  fi
  if ! { : >"$out_file"; } 2>/dev/null; then
    bashunit::runner::capture_failure_to_slot 'Failed to capture test output: destination cannot be opened.'
    return 1
  fi
  local capture_fd=9
  while [ "$capture_fd" -le 63 ]; do
    if ! { : <&"$capture_fd"; } 2>/dev/null; then break; fi
    capture_fd=$((capture_fd + 1))
  done
  if [ "$capture_fd" -gt 63 ] || ! eval "exec $capture_fd<\"\$out_file\""; then
    bashunit::runner::capture_failure_to_slot 'Failed to capture test output: reader cannot be opened.'
    return 1
  fi
  _BASHUNIT_RUNNER_ACTIVE_TEST_KIND=tree
  set +m
  (bashunit::runner::execute_test_body "$@") <&0 >"$out_file" 2>&1 &
  _BASHUNIT_RUNNER_ACTIVE_TEST_PID=$!
  set +m
  local status=0
  wait "$_BASHUNIT_RUNNER_ACTIVE_TEST_PID" 2>/dev/null || status=$?
  _BASHUNIT_RUNNER_ACTIVE_TEST_PID=""
  bashunit::runner::read_output "$capture_fd"
  eval "exec $capture_fd<&-"
  while :; do
    case "$_BASHUNIT_RUNNER_EXEC_OUT" in
    *$'\n') _BASHUNIT_RUNNER_EXEC_OUT=${_BASHUNIT_RUNNER_EXEC_OUT%$'\n'} ;;
    *) break ;;
    esac
  done
  bashunit::runner::require_result "$status"
  return "$status"
}

# Runs a test body in a parallel worker.
function bashunit::runner::run_in_worker() {
  # `|| status=$?` would turn errexit off inside the whole body.
  _BASHUNIT_RUNNER_EXEC_OUT=$(bashunit::runner::execute_test_body "$@")
  local status=$?

  bashunit::runner::require_result "$status"
}

_BASHUNIT_RUNNER_RESULT_OUT=""

# Writes the result in a captured output into the slot. Bash 3.0 counts bytes that
# are no valid UTF-8 differently when it cuts, so then it has to be searched.
# Arguments: $1 - the captured output, $2 - the part of it before the result
function bashunit::runner::result_to_slot() {
  _BASHUNIT_RUNNER_RESULT_OUT=${1:${#2}}
  case "$_BASHUNIT_RUNNER_RESULT_OUT" in
  '##ASSERTIONS_FAILED='*) ;;
  *) _BASHUNIT_RUNNER_RESULT_OUT="##ASSERTIONS_FAILED=${1##*'##ASSERTIONS_FAILED='}" ;;
  esac
}

# Makes the captured output of a test body end with a result.
# Arguments: $1 - the status that the body ended with
function bashunit::runner::require_result() {
  local captured=$_BASHUNIT_RUNNER_EXEC_OUT
  # A background process, or an EXIT trap that the test set, can print after it.
  case "$captured" in
  *'##ASSERTIONS_FAILED='*$'\n'*)
    local before=${captured%'##ASSERTIONS_FAILED='*}
    bashunit::runner::result_to_slot "$captured" "$before"
    _BASHUNIT_RUNNER_EXEC_OUT=$before${_BASHUNIT_RUNNER_RESULT_OUT%%$'\n'*}
    return 0
    ;;
  *'##ASSERTIONS_FAILED='*'##TEST_EXIT_CODE='*) return 0 ;;
  esac

  # Without a failure to report, nobody can tell how the test ended. Zero
  # assertions make it risky.
  local message=$captured exit_code=0
  if [ "$1" -ne 0 ] || [ -f "$_BASHUNIT_STATE_FAILURE_MARKER" ]; then
    [ -z "$message" ] || message="$message"$'\n'
    message="${message}The test ended with exit status $1 and without a result."
    message="$message It was killed, called exec, or called exit after it set its own EXIT trap."
    exit_code=1
  fi
  bashunit::runner::capture_failure_to_slot "$message" "$exit_code"
}

# Arguments: $1 - the output, $2 - the exit code of the result, 1 by default
function bashunit::runner::capture_failure_to_slot() {
  _BASHUNIT_RUNNER_EXEC_OUT="$1
##ASSERTIONS_FAILED=0##ASSERTIONS_PASSED=0##ASSERTIONS_SKIPPED=0\
##ASSERTIONS_INCOMPLETE=0##ASSERTIONS_SNAPSHOT=0##TEST_EXIT_CODE=${2:-1}\
##TEST_HOOK_FAILURE=##TEST_HOOK_MESSAGE=##TEST_TITLE=##TEST_OUTPUT=##"
}

function bashunit::runner::process_tree_to_slot() {
  local snapshot pid parent position=0 current
  local -a pending=()
  local IFS=$' \t\n'
  _BASHUNIT_RUNNER_PROCESS_TREE_OUT=""
  for pid in $1; do
    case "$pid" in '' | *[!0-9]* | 0 | 1 | "$$") continue ;; esac
    case " $_BASHUNIT_RUNNER_PROCESS_TREE_OUT " in *" $pid "*) continue ;; esac
    pending[${#pending[@]}]=$pid
    _BASHUNIT_RUNNER_PROCESS_TREE_OUT="$_BASHUNIT_RUNNER_PROCESS_TREE_OUT $pid"
  done
  [ -n "$_BASHUNIT_PS" ] || return 1
  snapshot=$("$_BASHUNIT_PS" -e -o pid= -o ppid=) || return 1
  while [ "$position" -lt "${#pending[@]}" ]; do
    current=${pending[position]}
    while read -r pid parent; do
      if [ "$parent" = "$current" ]; then
        case "$pid" in '' | *[!0-9]* | 0 | 1 | "$$") continue ;; esac
        case " $_BASHUNIT_RUNNER_PROCESS_TREE_OUT " in *" $pid "*) continue ;; esac
        pending[${#pending[@]}]=$pid
        _BASHUNIT_RUNNER_PROCESS_TREE_OUT="$_BASHUNIT_RUNNER_PROCESS_TREE_OUT $pid"
      fi
    done <<PROCESSES
$snapshot
PROCESSES
    position=$((position + 1))
  done
}

function bashunit::runner::signal_test_processes() {
  local signal="$1" kind="$2" targets="$3" pid
  local IFS=$' \t\n'
  for pid in $targets; do
    case "$pid" in '' | *[!0-9]* | 0 | 1 | "$$") continue ;; esac
    if [ "$kind" = group ]; then
      bashunit::runner::signal -"$signal" -"$pid" || builtin kill -"$signal" "$pid" 2>/dev/null || true
    else
      bashunit::runner::signal -"$signal" "$pid" || true
    fi
  done
}

# Whether one of the processes still runs. The system can go on to list one that has ended, in
# some containers for ever.
# Arguments: $1 - group or tree, $2 - the processes
function bashunit::runner::is_test_process_left() {
  local kind="$1" pid state snapshot listed=""
  local IFS=$' \t\n'
  for pid in $2; do
    if [ "$kind" = group ]; then
      if builtin kill -0 -"$pid" 2>/dev/null; then return 0; fi
    elif builtin kill -0 "$pid" 2>/dev/null; then
      listed="$listed $pid "
    fi
  done
  [ -n "$listed" ] || return 1
  # Not -p, which the ps of Alpine does not have.
  snapshot=$("$_BASHUNIT_PS" -e -o pid= -o stat= 2>/dev/null) || return 0
  while read -r pid state; do
    case "$listed" in *" $pid "*)
      case "$state" in Z*) ;; *) return 0 ;; esac
      ;;
    esac
  done <<PROCESSES
$snapshot
PROCESSES
  return 1
}

function bashunit::runner::stop_test_processes() {
  local kind="$1" roots="$2" target_pids="$2" pid watchdog_pid cleanup_pending=false
  local exit_depth=$_BASHUNIT_ENV_EXIT_DEPTH
  local IFS=$' \t\n'
  [ -n "$roots" ] || return 0
  # A run that is over has deleted it.
  if [ -d "$_BASHUNIT_RUN_OUTPUT_DIR" ] && bashunit::env::ensure_run_output_dir; then
    : >"$_BASHUNIT_RUN_OUTPUT_DIR/interrupted"
  fi
  if [ "$kind" = tree ]; then
    # Foreground bodies share the terminal group, so signal only their owned descendants.
    bashunit::runner::process_tree_to_slot "$roots" || true
    target_pids="$_BASHUNIT_RUNNER_PROCESS_TREE_OUT"
  fi
  # Killed right after its start, the watchdog would run the EXIT trap of this shell on
  # Bash 3.0 and delete the scratch folder.
  _BASHUNIT_ENV_EXIT_DEPTH=none
  set -m
  (
    local watchdog_target_pids="$target_pids"
    exec 3>&- 5>&-
    "$_BASHUNIT_SLEEP" 2
    if [ "$kind" = tree ]; then
      bashunit::runner::process_tree_to_slot "$watchdog_target_pids" || true
      watchdog_target_pids="$_BASHUNIT_RUNNER_PROCESS_TREE_OUT"
    fi
    bashunit::runner::signal_test_processes KILL "$kind" "$watchdog_target_pids"
  ) </dev/null >/dev/null 2>&1 &
  watchdog_pid=$!
  set +m
  _BASHUNIT_ENV_EXIT_DEPTH=$exit_depth
  bashunit::runner::signal_test_processes TERM "$kind" "$target_pids"
  for pid in $roots; do
    bashunit::runner::wait_in_handler "$pid"
  done
  # A process needs a moment to end after its signal.
  local tries=0
  while bashunit::runner::is_test_process_left "$kind" "$target_pids"; do
    tries=$((tries + 1))
    if [ "$tries" -gt 50 ]; then
      cleanup_pending=true
      break
    fi
    "$_BASHUNIT_SLEEP" 0.02
  done
  if [ "$cleanup_pending" = false ]; then
    if ! builtin kill -TERM -"$watchdog_pid" 2>/dev/null; then
      bashunit::dependencies::run pkill -P "$watchdog_pid" 2>/dev/null || true
      bashunit::runner::signal -TERM "$watchdog_pid" || true
    fi
  fi
  wait "$watchdog_pid" 2>/dev/null || true
}

function bashunit::runner::stop_active_test() {
  if [ -n "$_BASHUNIT_RUNNER_ACTIVE_TEST_PID" ]; then
    bashunit::runner::stop_test_processes "$_BASHUNIT_RUNNER_ACTIVE_TEST_KIND" "$_BASHUNIT_RUNNER_ACTIVE_TEST_PID"
    _BASHUNIT_RUNNER_ACTIVE_TEST_PID=""
  fi
  if [ -n "$_BASHUNIT_RUNNER_ACTIVE_WATCHDOG_PID" ]; then
    bashunit::runner::process_tree_to_slot "$_BASHUNIT_RUNNER_ACTIVE_WATCHDOG_PID" || true
    bashunit::runner::signal_test_processes KILL tree "$_BASHUNIT_RUNNER_PROCESS_TREE_OUT"
    bashunit::runner::wait_in_handler "$_BASHUNIT_RUNNER_ACTIVE_WATCHDOG_PID"
    _BASHUNIT_RUNNER_ACTIVE_WATCHDOG_PID=""
  fi
}

# Makes the captured output of a timed-out test end with a result. When its tear_down
# ended in time, there is one, with the assertions before the timeout.
function bashunit::runner::require_timeout_result() {
  case "$_BASHUNIT_RUNNER_EXEC_OUT" in
  *'##ASSERTIONS_FAILED='*'##TEST_EXIT_CODE='*'##'*) ;;
  *)
    bashunit::runner::capture_failure_to_slot "$_BASHUNIT_RUNNER_EXEC_OUT" 124
    return 0
    ;;
  esac
  local before=${_BASHUNIT_RUNNER_EXEC_OUT%'##ASSERTIONS_FAILED='*}
  bashunit::runner::result_to_slot "$_BASHUNIT_RUNNER_EXEC_OUT" "$before"
  local result=$_BASHUNIT_RUNNER_RESULT_OUT
  case "$result" in *$'\n'*) result=${result%%$'\n'*} ;; esac
  # The body can have passed, with a tear_down that was too slow.
  result="${result%%'##TEST_EXIT_CODE='*}##TEST_EXIT_CODE=124##${result#*'##TEST_EXIT_CODE='*'##'}"
  _BASHUNIT_RUNNER_EXEC_OUT=$before$result
}

# Sends a signal to a process of the run, without a message when it is gone. A test file
# can have a double of `kill`.
# Arguments: as for kill
function bashunit::runner::signal() {
  builtin kill "$@" 2>/dev/null
}

# Runs a test with a watchdog that ends it after BASHUNIT_TEST_TIMEOUT seconds. The test has a
# process group of its own, because it usually hangs in a child process.
# Writes the captured result to _BASHUNIT_RUNNER_EXEC_OUT and "true"/"false" to
# _BASHUNIT_RUNNER_TIMED_OUT.
# Arguments: $1 function name, $@ test args
function bashunit::runner::run_with_timeout() {
  local fn_name=$1
  shift
  local secs=$_BASHUNIT_RUNNER_TIMEOUT_SECS

  _BASHUNIT_RUNNER_TIMED_OUT="false"
  if ! bashunit::env::ensure_run_output_dir; then
    bashunit::runner::capture_failure_to_slot 'Failed to capture test output: run directory is unavailable.'
    return 1
  fi
  # No other attempt has the name of this marker, and the end of the run deletes its folder.
  local out_file="$_BASHUNIT_STATE_FAILURE_MARKER.out"
  local _BASHUNIT_RUNNER_TIMEOUT_MARKER_FILE="$_BASHUNIT_STATE_FAILURE_MARKER.timeout"

  # With set -m, each job has a group of its own. The test needs ( ), because a { } in the
  # background does not run its EXIT trap, and the result would be lost.
  set -m
  _BASHUNIT_RUNNER_ACTIVE_TEST_KIND=group
  (bashunit::runner::execute_test_body "$fn_name" "$@") >"$out_file" 2>&1 &
  local test_pid=$!
  _BASHUNIT_RUNNER_ACTIVE_TEST_PID=$test_pid
  (
    # A watchdog that is left behind must not hold the output of the caller open. With exec, because
    # a redirect for one command keeps copies on descriptors from 10 up, which children inherit.
    exec 3>&- 5>&-
    # In steps, and only while the run and the test are there. A watchdog can be left behind, and
    # at the end of its time the number of the test can belong to another process. `$$` is the run,
    # also in this subshell.
    waited=0
    while [ "$waited" -lt "$secs" ]; do
      bashunit::runner::signal -0 "$$" || exit 0
      bashunit::runner::signal -0 "$test_pid" || exit 0
      "$_BASHUNIT_SLEEP" 1
      waited=$((waited + 1))
    done
    # A test that has ended did not time out.
    bashunit::runner::signal -0 "$test_pid" || exit 0
    # The watchdog has to stay from here on, to kill the test when the run is stopped as well.
    trap '' TERM
    : >"$_BASHUNIT_RUNNER_TIMEOUT_MARKER_FILE"
    bashunit::runner::signal -TERM -"$test_pid"
    # Waits for the end of the test, which still has to run its tear_down. At most two seconds,
    # because the hook can hang as well.
    grace_ticks=0
    while [ "$grace_ticks" -lt 20 ]; do
      bashunit::runner::signal -0 "$test_pid" || break
      "$_BASHUNIT_SLEEP" 0.1
      grace_ticks=$((grace_ticks + 1))
    done
    bashunit::runner::signal -KILL -"$test_pid"
  ) </dev/null >/dev/null 2>&1 &
  local watchdog_pid=$!
  _BASHUNIT_RUNNER_ACTIVE_WATCHDOG_PID=$watchdog_pid
  set +m

  wait "$test_pid" 2>/dev/null
  local status=$?
  _BASHUNIT_RUNNER_ACTIVE_TEST_PID=""
  # By its number and its group: set -m does not always give a job a group in a shell without a
  # terminal. The group also has the `sleep`. One that is missed would end a later test.
  bashunit::runner::signal -TERM "$watchdog_pid"
  bashunit::runner::signal -TERM -"$watchdog_pid"
  wait "$watchdog_pid" 2>/dev/null
  _BASHUNIT_RUNNER_ACTIVE_WATCHDOG_PID=""

  _BASHUNIT_RUNNER_EXEC_OUT="$(bashunit::dependencies::run cat "$out_file" 2>/dev/null)"
  if [ -f "$_BASHUNIT_RUNNER_TIMEOUT_MARKER_FILE" ]; then
    _BASHUNIT_RUNNER_TIMED_OUT="true"
    bashunit::runner::read_stopped_command "$_BASHUNIT_RUNNER_TIMEOUT_MARKER_FILE"
    bashunit::runner::require_timeout_result
  else
    bashunit::runner::require_result "$status"
  fi

  bashunit::dependencies::run rm -f "$out_file" "$_BASHUNIT_RUNNER_TIMEOUT_MARKER_FILE"
}

function bashunit::runner::run_test() {
  local start_time=0

  local test_file="$1"
  shift
  local fn_name="$1"
  shift

  bashunit::internal_log "Running test" "$fn_name" "$*"
  bashunit::runner::export_test_identity "$test_file" "$fn_name"
  bashunit::rerun::record_ran "$test_file" "$fn_name"

  bashunit::state::reset_test_title
  bashunit::runner::apply_interpolated_title "$fn_name" "$@"
  local interpolated_fn_name=$_BASHUNIT_RUNNER_INTERP_OUT
  local current_assertions_failed="$_BASHUNIT_ASSERTIONS_FAILED"
  local current_assertions_snapshot="$_BASHUNIT_ASSERTIONS_SNAPSHOT"
  local current_assertions_incomplete="$_BASHUNIT_ASSERTIONS_INCOMPLETE"
  local current_assertions_skipped="$_BASHUNIT_ASSERTIONS_SKIPPED"

  # Preserve stdout on FD 3 for test bodies that detach stderr from capture,
  # as pinned by tests/unit/project/redirect_error_test.sh. Watchdogs must close
  # this inherited descriptor so they cannot keep output pipes alive.
  exec 3>&1

  bashunit::runner::prepare_test_limits "$fn_name"
  local retry_max=$_BASHUNIT_RUNNER_RETRY_MAX_OUT
  local repeat_max=$_BASHUNIT_RUNNER_REPEAT_MAX_OUT
  local measure_duration=$_BASHUNIT_RUNNER_MEASURE_DURATION_OUT
  bashunit::runner::run_test_attempts "$retry_max" "$repeat_max" "$measure_duration" \
    "$test_file" "$fn_name" "$@"
  local test_execution_result=$_BASHUNIT_RUNNER_ATTEMPT_RESULT_OUT
  local timed_out=$_BASHUNIT_RUNNER_ATTEMPT_TIMED_OUT_OUT
  local retries_used=$_BASHUNIT_RUNNER_ATTEMPT_RETRIES_OUT
  local first_failure=$_BASHUNIT_RUNNER_ATTEMPT_FIRST_FAILURE_OUT
  local repeat_note=""
  if [ "$_BASHUNIT_RUNNER_ATTEMPT_FAILED_ITERATION_OUT" -gt 0 ] && [ "$repeat_max" -gt 1 ]; then
    repeat_note="(failed on iteration $_BASHUNIT_RUNNER_ATTEMPT_FAILED_ITERATION_OUT of $repeat_max)"
  fi
  local attempt_runtime_error=$_BASHUNIT_RUNNER_ATTEMPT_ERROR_OUT
  local attempt_display_output=$_BASHUNIT_RUNNER_ATTEMPT_DISPLAY_OUT
  start_time=$_BASHUNIT_RUNNER_ATTEMPT_START_OUT

  # Only this shell knows the number of retries and the error, and the main shell only gets the
  # result. The readers search for each name, so a field more does no harm.
  local has_runtime_error=0
  [ -z "$attempt_runtime_error" ] || has_runtime_error=1
  test_execution_result="$test_execution_result##TEST_RETRIES=$retries_used##TEST_RUNTIME_ERROR=$has_runtime_error##"

  exec 3>&-

  local duration=0
  if [ "$measure_duration" = true ]; then
    bashunit::clock::now_to_slot
    local end_time=$_BASHUNIT_CLOCK_NOW_OUT
    duration=$(((end_time - start_time) / 1000000))
  fi

  if bashunit::env::is_profile_enabled; then
    bashunit::runner::record_profile "$duration" "$interpolated_fn_name" "$test_file"
  fi

  if bashunit::env::is_verbose_enabled; then
    bashunit::runner::print_verbose_test_summary \
      "$test_file" "$fn_name" "$duration" "$_BASHUNIT_RUNNER_ATTEMPT_OUTPUT_OUT" "$test_execution_result"
  fi

  bashunit::runner::decode_subshell_output "$test_execution_result"
  local subshell_output=$_BASHUNIT_RUNNER_SUBSHELL_OUTPUT_OUT

  if [ -n "$subshell_output" ]; then
    bashunit::runner::extract_subshell_type "$subshell_output"
    local type=$_BASHUNIT_RUNNER_TYPE_OUT
    bashunit::state::plain_output_to_slot "$subshell_output"
    subshell_output=$_BASHUNIT_STATE_PLAIN_OUTPUT_OUT
    case "$type:$repeat_note" in
    fail*:?*) subshell_output="$subshell_output"$'\n'"    $repeat_note" ;;
    esac
    if ! bashunit::env::is_failures_only_enabled; then
      bashunit::console_results::print_line "$type" "$subshell_output"
    fi
  fi

  local runtime_output=$attempt_display_output
  local runtime_error=$attempt_runtime_error

  # For the reports, see add_test.
  local _BASHUNIT_REPORTS_CURRENT_FUNCTION="$fn_name" _BASHUNIT_REPORTS_CURRENT_COMPARED=$_BASHUNIT_STATE_FAILURE_MARKER
  bashunit::runner::extract_encoded_field "$test_execution_result" TEST_FAILURE_LINE
  local _BASHUNIT_REPORTS_CURRENT_FAILURE_LINE=$_BASHUNIT_RUNNER_FIELD_OUT
  bashunit::reports::set_current_test_output "$runtime_output" "$subshell_output"

  bashunit::runner::record_test_result "$@"
}

# Reads run_test's per-test context through Bash dynamic scope to keep the hot-path call count.
function bashunit::runner::record_test_result() {
  # A previous test's exit code must not carry into this result.
  _BASHUNIT_TEST_EXIT_CODE=0
  if bashunit::parallel::is_enabled; then
    bashunit::runner::parse_result_parallel "$fn_name" "$test_execution_result" "$@"
  else
    bashunit::runner::parse_result_sync "$fn_name" "$test_execution_result"
  fi

  local test_exit_code="$_BASHUNIT_TEST_EXIT_CODE"

  bashunit::runner::compute_total_assertions "$test_execution_result"
  local total_assertions=$_BASHUNIT_RUNNER_TOTAL_OUT

  bashunit::runner::extract_encoded_field "$test_execution_result" "TEST_TITLE"
  local encoded_test_title=$_BASHUNIT_RUNNER_FIELD_OUT
  bashunit::runner::hook_failure_to_slots "$test_execution_result" "$timed_out"
  local hook_failure=$_BASHUNIT_RUNNER_HOOK_FAILURE_OUT hook_message=$_BASHUNIT_RUNNER_HOOK_MESSAGE_OUT

  local test_title=""
  [ -n "$encoded_test_title" ] && test_title="$(bashunit::helper::decode_base64 "$encoded_test_title")"

  bashunit::set_test_title "$test_title"
  bashunit::helper::normalize_test_function_name_to_slot "$fn_name" "$interpolated_fn_name"
  local label=$_BASHUNIT_HELPER_NORMALIZED_OUT
  bashunit::state::reset_test_title
  bashunit::state::reset_current_test_interpolated_function_name

  if bashunit::runner::has_test_error "$runtime_error" "$test_exit_code" "$timed_out"; then
    local failed_assertions=""
    if [ "$_BASHUNIT_STATE_COUNTS_FAILED_OUT" -gt 0 ] || [ "$timed_out" = true ]; then
      failed_assertions=$subshell_output
    fi
    bashunit::runner::report_test_error "$test_file" "$fn_name" "$label" "$duration" \
      "$total_assertions" "$runtime_error" "$runtime_output" "$test_exit_code" \
      "$hook_failure" "$hook_message" "$timed_out" "$repeat_note" "$failed_assertions"
    return
  fi

  if [ "$current_assertions_failed" != "$_BASHUNIT_ASSERTIONS_FAILED" ]; then
    bashunit::runner::report_assertion_failure "$test_file" "$fn_name" "$label" "$duration" \
      "$total_assertions" "$subshell_output" "$runtime_output"
    return
  fi

  if [ "$current_assertions_snapshot" != "$_BASHUNIT_ASSERTIONS_SNAPSHOT" ]; then
    bashunit::state::add_tests_snapshot
    if ! bashunit::env::is_failures_only_enabled; then
      bashunit::console_results::print_snapshot_test "$label"
    fi
    bashunit::reports::add_test_snapshot "$test_file" "$label$_BASHUNIT_TEST_ROW" "$duration" "$total_assertions"
    bashunit::internal_log "Test snapshot" "$label"
    return
  fi

  if [ "$current_assertions_incomplete" != "$_BASHUNIT_ASSERTIONS_INCOMPLETE" ]; then
    bashunit::runner::reason_to_slot "$test_execution_result"
    bashunit::runner::report_incomplete_test "$test_file" "$fn_name" "$label" "$duration" \
      "$total_assertions" "$subshell_output" "$_BASHUNIT_RUNNER_TEXT_OUT"
    return
  fi

  if [ "$current_assertions_skipped" != "$_BASHUNIT_ASSERTIONS_SKIPPED" ]; then
    bashunit::runner::reason_to_slot "$test_execution_result"
    bashunit::runner::report_skipped_test "$test_file" "$fn_name" "$label" "$duration" \
      "$total_assertions" "$subshell_output" "$_BASHUNIT_RUNNER_TEXT_OUT"
    return
  fi

  if [ "$total_assertions" -eq 0 ]; then
    bashunit::runner::report_risky_test "$test_file" "$fn_name" "$label" "$duration"
    return
  fi

  bashunit::runner::report_passed_test "$test_file" "$label" "$duration" \
    "$total_assertions" "$retries_used" "$retry_max" "$first_failure"
}

_BASHUNIT_RUNNER_HOOK_FAILURE_OUT=""
_BASHUNIT_RUNNER_HOOK_MESSAGE_OUT=""

# Writes the hook that failed and its message into the slots.
# Arguments: $1 - the result of a test, $2 - whether it timed out
function bashunit::runner::hook_failure_to_slots() {
  _BASHUNIT_RUNNER_HOOK_FAILURE_OUT="" _BASHUNIT_RUNNER_HOOK_MESSAGE_OUT=""
  [ "$2" != true ] || return 0
  bashunit::runner::extract_encoded_field "$1" "TEST_HOOK_FAILURE"
  _BASHUNIT_RUNNER_HOOK_FAILURE_OUT=$_BASHUNIT_RUNNER_FIELD_OUT
  bashunit::runner::extract_encoded_field "$1" "TEST_HOOK_MESSAGE"
  bashunit::runner::decode_text_to_slot "$_BASHUNIT_RUNNER_FIELD_OUT"
  _BASHUNIT_RUNNER_HOOK_MESSAGE_OUT=$_BASHUNIT_RUNNER_TEXT_OUT
}

# After a failed assertion, the status of the test says nothing new. An error of the shell does.
# Arguments: $1 - runtime error, $2 - exit code, $3 - whether the test timed out
function bashunit::runner::has_test_error() {
  [ -z "$1" ] || return 0
  [ "$2" -ne 0 ] || return 1
  [ "$_BASHUNIT_STATE_COUNTS_FAILED_OUT" -eq 0 ] || [ "$3" = true ]
}

_BASHUNIT_RUNNER_RETRY_MAX_OUT=0
_BASHUNIT_RUNNER_REPEAT_MAX_OUT=1
_BASHUNIT_RUNNER_MEASURE_DURATION_OUT=false

# Resolves one test's timeout (into _BASHUNIT_RUNNER_TIMEOUT_SECS), retry and
# repeat limits, and whether its duration is measured, then names its sandbox
# violation file.
function bashunit::runner::prepare_test_limits() {
  local fn_name=$1

  # An annotation wins over the option, also when it allows more time. `@timeout 0` has no limit.
  bashunit::helper::annotations_for_function "$fn_name"
  if bashunit::env::is_test_timeout_enabled; then
    _BASHUNIT_RUNNER_TIMEOUT_SECS=${BASHUNIT_TEST_TIMEOUT:-0}
  else
    _BASHUNIT_RUNNER_TIMEOUT_SECS=0
  fi
  if [ -n "$_BASHUNIT_ANNOT_TIMEOUT_OUT" ]; then
    _BASHUNIT_RUNNER_TIMEOUT_SECS=$_BASHUNIT_ANNOT_TIMEOUT_OUT
  fi

  # Before the test starts, because both shells need the name.
  bashunit::sandbox::begin_test

  bashunit::env::resolve_retry_count
  _BASHUNIT_RUNNER_RETRY_MAX_OUT=$_BASHUNIT_RETRY_VALIDATED
  if [ -n "$_BASHUNIT_ANNOT_RETRY_OUT" ]; then
    _BASHUNIT_RUNNER_RETRY_MAX_OUT=$_BASHUNIT_ANNOT_RETRY_OUT
  fi
  bashunit::env::resolve_repeat_count
  _BASHUNIT_RUNNER_REPEAT_MAX_OUT=$_BASHUNIT_REPEAT_VALIDATED
  _BASHUNIT_RUNNER_MEASURE_DURATION_OUT=false
  if bashunit::runner::needs_test_duration; then
    _BASHUNIT_RUNNER_MEASURE_DURATION_OUT=true
  fi
}

_BASHUNIT_RUNNER_ATTEMPT_RESULT_OUT=""
_BASHUNIT_RUNNER_ATTEMPT_TIMED_OUT_OUT="false"
_BASHUNIT_RUNNER_ATTEMPT_RETRIES_OUT=0
_BASHUNIT_RUNNER_ATTEMPT_FIRST_FAILURE_OUT=""
_BASHUNIT_RUNNER_ATTEMPT_FAILED_ITERATION_OUT=0
_BASHUNIT_RUNNER_ATTEMPT_ERROR_OUT=""
_BASHUNIT_RUNNER_ATTEMPT_DISPLAY_OUT=""
_BASHUNIT_RUNNER_ATTEMPT_OUTPUT_OUT=""
_BASHUNIT_RUNNER_ATTEMPT_START_OUT=0

_BASHUNIT_RUNNER_ATTEMPT_SEQ=0

# The counter tells the attempts of one shell apart, the ordinals the shells.
function bashunit::runner::name_failure_marker() {
  _BASHUNIT_RUNNER_ATTEMPT_SEQ=$((_BASHUNIT_RUNNER_ATTEMPT_SEQ + 1))
  local slot="${_BASHUNIT_RUNNER_FILE_SLOT}_${_BASHUNIT_RUNNER_RESULT_ORDINAL}_$_BASHUNIT_RUNNER_ATTEMPT_SEQ"
  _BASHUNIT_STATE_FAILURE_MARKER="$_BASHUNIT_RUN_OUTPUT_DIR/failed_$slot"
}

# Runs one test under --repeat and --retry, writing the final attempt's result
# and how it was reached into the _BASHUNIT_RUNNER_ATTEMPT_* slots.
# Arguments: $1 retry max, $2 repeat max, $3 measure duration, $4 test file,
#            $5 function name, rest the provider arguments
function bashunit::runner::run_test_attempts() {
  local retry_max=$1
  local repeat_max=$2
  local measure_duration=$3
  local test_file=$4
  local fn_name=$5
  shift 5

  local start_time=0
  local test_execution_result
  local timed_out="false"
  local retries_used=0
  local iteration=0
  local failed_iteration=0
  # Only the result of the last attempt counts, so a test is reported once. A worker does its
  # retries itself.
  # Each iteration of --repeat has all retries of --retry, and the first one that fails is the
  # last.
  while [ "$iteration" -lt "$repeat_max" ]; do
    iteration=$((iteration + 1))
    retries_used=0
    while :; do
      if [ "$measure_duration" = true ]; then
        bashunit::clock::now_to_slot
        start_time=$_BASHUNIT_CLOCK_NOW_OUT
      fi
      bashunit::runner::name_failure_marker
      if [ "$_BASHUNIT_RUNNER_TIMEOUT_SECS" -gt 0 ]; then
        bashunit::runner::run_with_timeout "$fn_name" "$@"
        test_execution_result="$_BASHUNIT_RUNNER_EXEC_OUT"
        timed_out="$_BASHUNIT_RUNNER_TIMED_OUT"
      elif bashunit::parallel::is_enabled && [ "${in_workers:-true}" = true ]; then
        bashunit::runner::run_in_worker "$fn_name" "$@"
        test_execution_result="$_BASHUNIT_RUNNER_EXEC_OUT"
      else
        bashunit::runner::run_without_timeout "$fn_name" "$@"
        test_execution_result="$_BASHUNIT_RUNNER_EXEC_OUT"
      fi
      # Not in the shell of the test: an EXIT trap that it set can still use them,
      # and a killed test removes nothing.
      bashunit::cleanup_testcase_temp_files
      # The result is at the end. Every search through a long output takes seconds
      # on Bash 3, so from here on only the result itself is searched.
      local attempt_runtime_output="${test_execution_result%'##ASSERTIONS_FAILED='*}"
      bashunit::runner::result_to_slot "$test_execution_result" "$attempt_runtime_output"
      test_execution_result=$_BASHUNIT_RUNNER_RESULT_OUT
      # The counts first, because detect_runtime_error needs the exit code for an error in another
      # language.
      bashunit::runner::extract_result_counts "$test_execution_result"
      bashunit::runner::detect_attempt_error "$test_execution_result" "$attempt_runtime_output" \
        "$_BASHUNIT_STATE_COUNTS_EXIT_CODE_OUT"
      local attempt_runtime_error=$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT
      local attempt_display_output=$_BASHUNIT_RUNNER_RUNTIME_OUTPUT_OUT
      # An error did not end a timed-out test, so it stays in the output.
      [ "$timed_out" != true ] || attempt_runtime_error="" attempt_display_output=$attempt_runtime_output
      # The same rule as for the report below.
      if [ -z "$attempt_runtime_error" ] &&
        [ "$_BASHUNIT_STATE_COUNTS_EXIT_CODE_OUT" -eq 0 ] &&
        [ "$_BASHUNIT_STATE_COUNTS_FAILED_OUT" -eq 0 ]; then
        break
      fi
      [ "$retries_used" -ge "$retry_max" ] && break
      # The next attempt overwrites this one, and the first failure is the only evidence of
      # what the flakiness looks like.
      if [ "$retries_used" -eq 0 ]; then
        bashunit::runner::first_failure_to_slot "$test_file" "$test_execution_result" \
          "$attempt_runtime_error" "$attempt_display_output" "$timed_out"
      fi
      retries_used=$((retries_used + 1))
    done

    # A failure here is left after all retries.
    if [ -n "$attempt_runtime_error" ] ||
      [ "$_BASHUNIT_STATE_COUNTS_EXIT_CODE_OUT" -ne 0 ] ||
      [ "$_BASHUNIT_STATE_COUNTS_FAILED_OUT" -ne 0 ]; then
      failed_iteration=$iteration
      break
    fi
  done

  _BASHUNIT_RUNNER_ATTEMPT_RESULT_OUT=$test_execution_result
  _BASHUNIT_RUNNER_ATTEMPT_TIMED_OUT_OUT=$timed_out
  _BASHUNIT_RUNNER_ATTEMPT_RETRIES_OUT=$retries_used
  _BASHUNIT_RUNNER_ATTEMPT_FAILED_ITERATION_OUT=$failed_iteration
  _BASHUNIT_RUNNER_ATTEMPT_ERROR_OUT=$attempt_runtime_error
  _BASHUNIT_RUNNER_ATTEMPT_DISPLAY_OUT=$attempt_display_output
  _BASHUNIT_RUNNER_ATTEMPT_OUTPUT_OUT=$attempt_runtime_output
  _BASHUNIT_RUNNER_ATTEMPT_START_OUT=$start_time
}

# Writes why the first attempt of a test failed into the slot, as the reports show it when a
# later one passes.
# Arguments: $1 - test file, $2 - result, $3 - runtime error, $4 - what the test printed,
#            $5 - whether it timed out
function bashunit::runner::first_failure_to_slot() {
  _BASHUNIT_RUNNER_ATTEMPT_FIRST_FAILURE_OUT=""
  bashunit::reports::is_enabled || return 0
  local failed_assertions=""
  if [ "$_BASHUNIT_STATE_COUNTS_FAILED_OUT" -gt 0 ] || [ "$5" = true ]; then
    bashunit::runner::decode_subshell_output "$2"
    bashunit::state::plain_output_to_slot "$_BASHUNIT_RUNNER_SUBSHELL_OUTPUT_OUT"
    failed_assertions=$_BASHUNIT_STATE_PLAIN_OUTPUT_OUT
  fi
  if ! bashunit::runner::has_test_error "$3" "$_BASHUNIT_STATE_COUNTS_EXIT_CODE_OUT" "$5"; then
    _BASHUNIT_RUNNER_ATTEMPT_FIRST_FAILURE_OUT=$failed_assertions
    return 0
  fi

  bashunit::runner::extract_encoded_field "$2" TEST_FAILURE_LINE
  local failure_line=$_BASHUNIT_RUNNER_FIELD_OUT
  bashunit::runner::hook_failure_to_slots "$2" "$5"
  bashunit::runner::explain_error "$1" "$3" "$4" "$_BASHUNIT_STATE_COUNTS_EXIT_CODE_OUT" \
    "$_BASHUNIT_RUNNER_HOOK_FAILURE_OUT" "$_BASHUNIT_RUNNER_HOOK_MESSAGE_OUT" "$5" "$failed_assertions" "$failure_line"
  bashunit::runner::reported_error_to_slot "$_BASHUNIT_RUNNER_ERROR_TEXT_OUT" \
    "$_BASHUNIT_RUNNER_ERROR_LOCATION_OUT" "$failed_assertions"
  _BASHUNIT_RUNNER_ATTEMPT_FIRST_FAILURE_OUT=$_BASHUNIT_RUNNER_REPORTED_ERROR_OUT
}

_BASHUNIT_RUNNER_REPORTED_ERROR_OUT=""

# Writes the message of an error for the reports into the slot. They have no other place for
# the failed assertions of the same test.
# Arguments: $1 - error, $2 - "<file>:<line>", if it is known, $3 - results of the assertions
function bashunit::runner::reported_error_to_slot() {
  _BASHUNIT_RUNNER_REPORTED_ERROR_OUT="$1${2:+ ($2)}"
  # Those of a stopped test can be a skip only.
  if [ "$_BASHUNIT_STATE_COUNTS_FAILED_OUT" -gt 0 ]; then
    _BASHUNIT_RUNNER_REPORTED_ERROR_OUT="$_BASHUNIT_RUNNER_REPORTED_ERROR_OUT"$'\n'"$3"
  fi
}

# Reports a test that errored: a runtime error, or a non-zero exit no failed
# assertion explains.
function bashunit::runner::report_test_error() {
  local test_file=$1
  local fn_name=$2
  local label=$3
  local duration=$4
  local total_assertions=$5
  local runtime_error=$6
  local runtime_output=$7
  local test_exit_code=$8
  local hook_failure=$9
  local hook_message=${10}
  local timed_out=${11}
  local repeat_note=${12}
  local failed_assertions=${13}

  local failure_label="$label" row=$_BASHUNIT_TEST_ROW
  local failure_function="$fn_name"
  if [ -n "$hook_failure" ]; then
    bashunit::helper::normalize_test_function_name_to_slot "$hook_failure"
    failure_label=$_BASHUNIT_HELPER_NORMALIZED_OUT
    row=""
    failure_function="$hook_failure"
  fi

  bashunit::state::add_tests_failed
  bashunit::rerun::record "$test_file" "$fn_name"
  bashunit::runner::explain_error "$test_file" "$runtime_error" "$runtime_output" "$test_exit_code" \
    "$hook_failure" "$hook_message" "$timed_out" "$failed_assertions" "$_BASHUNIT_REPORTS_CURRENT_FAILURE_LINE"
  local error_message="$_BASHUNIT_RUNNER_ERROR_TEXT_OUT${repeat_note:+ $repeat_note}"
  local location=$_BASHUNIT_RUNNER_ERROR_LOCATION_OUT
  runtime_output=$_BASHUNIT_RUNNER_ERROR_OUTPUT_OUT

  # Both values of a failed assertion belong to its line.
  if [ "${location%:*}" = "$test_file" ] && [ "${location##*:}" != "$_BASHUNIT_REPORTS_CURRENT_FAILURE_LINE" ]; then
    _BASHUNIT_REPORTS_CURRENT_FAILURE_LINE=${location##*:} _BASHUNIT_REPORTS_CURRENT_COMPARED=""
  fi
  # The error has the note already.
  local reported_assertions=$failed_assertions
  [ -z "$repeat_note" ] || reported_assertions=${failed_assertions%$'\n'"    $repeat_note"}
  bashunit::runner::reported_error_to_slot "$error_message" "$location" "$reported_assertions"
  bashunit::reports::add_test_failed "$test_file" "$failure_label$row" "$duration" "$total_assertions" \
    "$_BASHUNIT_RUNNER_REPORTED_ERROR_OUT"

  local shown_location=$location
  if [ -z "$location" ] && [ -n "$hook_failure" ]; then
    bashunit::runner::function_location_to_slot "$hook_failure" "$test_file"
    shown_location=$_BASHUNIT_RUNNER_FUNCTION_LOCATION_OUT
  fi
  bashunit::console_results::print_error_test "$failure_label$row" "$error_message" "$runtime_output" \
    "$shown_location"
  bashunit::runner::write_failure_result_output "$test_file" "$failure_function" \
    "$_BASHUNIT_CONSOLE_ERROR_OUT" "$runtime_output" "$fn_name" "${location:-unknown}" "$failed_assertions"
  bashunit::internal_log "Test error" "$failure_label" "$error_message"


  bashunit::runner::halt_if_stop_on_failure
}

function bashunit::runner::report_assertion_failure() {
  local test_file=$1
  local fn_name=$2
  local label=$3
  local duration=$4
  local total_assertions=$5
  local subshell_output=$6
  local runtime_output=$7

  bashunit::state::add_tests_failed
  bashunit::rerun::record "$test_file" "$fn_name"
  bashunit::reports::add_test_failed "$test_file" "$label$_BASHUNIT_TEST_ROW" "$duration" \
    "$total_assertions" "$subshell_output"
  local assertion_runtime_output
  assertion_runtime_output="$(
    bashunit::runner::extract_assertion_runtime_output "$runtime_output" "$subshell_output"
  )"
  bashunit::runner::write_failure_result_output \
    "$test_file" "$fn_name" "$subshell_output" "$assertion_runtime_output"

  bashunit::internal_log "Test failed" "$label"


  bashunit::runner::halt_if_stop_on_failure
}

# A test with no assertions: failed under --fail-on-risky, risky otherwise.
function bashunit::runner::report_risky_test() {
  local test_file=$1
  local fn_name=$2
  local label=$3
  local duration=$4
  local total_assertions=0

  if bashunit::env::is_fail_on_risky_enabled; then
    local risky_msg="Test has no assertions (risky)"
    bashunit::state::add_tests_failed
    bashunit::rerun::record "$test_file" "$fn_name"
    bashunit::console_results::print_error_test "$label$_BASHUNIT_TEST_ROW" "$risky_msg"
    bashunit::reports::add_test_failed \
      "$test_file" "$label$_BASHUNIT_TEST_ROW" "$duration" "$total_assertions" "$risky_msg"
    bashunit::runner::write_failure_result_output \
      "$test_file" "$fn_name" "$_BASHUNIT_CONSOLE_ERROR_OUT" "" "$fn_name" unknown
    bashunit::internal_log "Test failed (risky)" "$label"
    bashunit::runner::halt_if_stop_on_failure
    return
  fi
  bashunit::state::add_tests_risky
  if ! bashunit::env::is_failures_only_enabled; then
    bashunit::console_results::print_risky_test "${label}" "$duration"
  fi
  bashunit::reports::add_test_risky "$test_file" "$label$_BASHUNIT_TEST_ROW" "$duration" "$total_assertions"
  local risky_line="${_BASHUNIT_COLOR_RISKY}⚠ Risky${_BASHUNIT_COLOR_DEFAULT}: $label$_BASHUNIT_TEST_ROW"
  bashunit::runner::write_result_output "$test_file" "$fn_name" "$_BASHUNIT_TESTS_RISKY" \
    "$risky_line"$'\n'"    Test has no assertions" "$RISKY_OUTPUT_PATH"
  bashunit::internal_log "Test risky" "$label"
}

# Reports a passing test, flaky when it needed a retry to pass.
# Arguments: test file, label, duration, assertions, retries used, retry max, why the
#            first attempt failed
function bashunit::runner::report_passed_test() {
  local test_file=$1
  local label=$2
  local duration=$3
  local total_assertions=$4
  local retries_used=$5
  local retry_max=$6
  local first_failure=$7

  _BASHUNIT_RETRY_NOTE=""
  if [ "$retries_used" -gt 0 ]; then
    _BASHUNIT_RETRY_NOTE=" (retry $retries_used/$retry_max)"
  fi
  if ! bashunit::env::is_failures_only_enabled; then
    bashunit::console_results::print_successful_test "$label$_BASHUNIT_TEST_ROW" "$duration"
  fi
  _BASHUNIT_RETRY_NOTE=""
  bashunit::state::add_tests_passed
  # A flaky test has passed. Only --fail-on-flaky changes the exit code.
  if [ "$retries_used" -gt 0 ]; then
    bashunit::state::add_tests_flaky
    bashunit::reports::add_test_flaky "$test_file" "$label$_BASHUNIT_TEST_ROW" "$duration" \
      "$total_assertions" "$first_failure" "$retries_used"
    bashunit::internal_log "Test flaky" "$label" "retries:$retries_used"
    return
  fi
  bashunit::reports::add_test_passed "$test_file" "$label$_BASHUNIT_TEST_ROW" "$duration" "$total_assertions"
  bashunit::internal_log "Test passed" "$label"
}
