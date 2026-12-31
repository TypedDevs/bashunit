#!/usr/bin/env bash

# The run lifecycle: dispatch to the runner, aggregate, report, clean up.

# Shared by the run phases below, so none of them passes the file list through
# a $() capture, which would fork and split paths that contain spaces.
_BASHUNIT_MAIN_TEST_FILES=()
_BASHUNIT_MAIN_TEST_FILES_COUNT=0
_BASHUNIT_MAIN_EXIT_CODE=0

function bashunit::main::exec_tests() {
  _BASHUNIT_STOP_REQUESTED=false
  local filter=$1
  local tag_filter=$2
  local exclude_tag_filter=$3
  shift 3

  bashunit::main::collect_test_files "$filter" "$@"
  bashunit::main::require_test_files_or_exit
  bashunit::main::narrow_test_files
  bashunit::main::prepare_run "$filter"

  bashunit::runner::load_test_files "$filter" "$tag_filter" "$exclude_tag_filter" "${_BASHUNIT_MAIN_TEST_FILES[@]}"

  # Nothing ran, so there are no results to render, no reports to write and no
  # rerun cache to update. An empty selection is a valid answer to a query, so
  # this exits 0 where a real run would exit 1 with "No tests found".
  if bashunit::env::is_list_enabled; then
    bashunit::console_results::print_lookalikes "$_BASHUNIT_RUNNER_LOOKALIKES" >&2
    bashunit::runner::list_render_summary
    bashunit::env::cleanup_run_output_dir
    if [ "$_BASHUNIT_LIST_INCOMPLETE" = true ]; then
      exit 1
    fi
    exit 0
  fi

  bashunit::main::print_run_results
  bashunit::main::write_reports
  bashunit::main::finish_run
}

function bashunit::main::collect_test_files() {
  local filter=$1
  shift

  _BASHUNIT_MAIN_TEST_FILES=()
  _BASHUNIT_MAIN_TEST_FILES_COUNT=0
  # Fall back to BASHUNIT_DEFAULT_PATH only when no path was given. An explicit
  # path selecting nothing must stay empty and render No tests found.
  local _line
  if [ "$#" -gt 0 ] || [ "$_BASHUNIT_MAIN_PATHS_GIVEN" != true ]; then
    while IFS= read -r _line; do
      [ -z "$_line" ] && continue
      _BASHUNIT_MAIN_TEST_FILES[_BASHUNIT_MAIN_TEST_FILES_COUNT]="$_line"
      _BASHUNIT_MAIN_TEST_FILES_COUNT=$((_BASHUNIT_MAIN_TEST_FILES_COUNT + 1))
    done < <(bashunit::helper::load_test_files "$@")
  fi

  bashunit::internal_log "exec_tests" "filter:$filter" "files:${_BASHUNIT_MAIN_TEST_FILES[*]:-}"
}

function bashunit::main::require_test_files_or_exit() {
  # Show help only with no path. An explicit empty directory or shard is an
  # empty selection, without discovery falling back to the default suite.
  if [ "$_BASHUNIT_MAIN_TEST_FILES_COUNT" -eq 0 ] && [ "$_BASHUNIT_MAIN_PATHS_GIVEN" != true ]; then
    local message="Error: At least one file path is required."
    if bashunit::env::is_machine_output_enabled && ! bashunit::env::is_list_enabled; then
      _BASHUNIT_TEST_ARGUMENT_ERRORS=true bashunit::main::abort_argument_error '%s\n' "$message"
    fi
    printf '%s%s%s\n' "$_BASHUNIT_COLOR_FAILED" "$message" "$_BASHUNIT_COLOR_DEFAULT"
    bashunit::console_header::print_help
    exit 1
  fi
}

function bashunit::main::narrow_test_files() {
  # Keep only the test files git reports as touched since the ref. This narrows
  # after the "at least one path" guard on purpose: reaching zero files here is
  # a real answer, so it renders "No tests found" and exits 1, the same shape an
  # empty shard has, instead of the guard's "path is required" help dump.
  if bashunit::env::is_changed_enabled; then
    local _changed_ref
    _changed_ref=$(bashunit::helper::git_changed_ref)
    local -a _changed_files=()
    local _changed_file
    while IFS= read -r _changed_file; do
      [ -z "$_changed_file" ] && continue
      _changed_files[${#_changed_files[@]}]="$_changed_file"
    done < <(bashunit::helper::git_filter_changed "$_changed_ref" "${_BASHUNIT_MAIN_TEST_FILES[@]}")
    _BASHUNIT_MAIN_TEST_FILES=("${_changed_files[@]+"${_changed_files[@]}"}")
    _BASHUNIT_MAIN_TEST_FILES_COUNT=${#_BASHUNIT_MAIN_TEST_FILES[@]}
    bashunit::internal_log "changed" "ref:$_changed_ref" "files:$_BASHUNIT_MAIN_TEST_FILES_COUNT"
  fi

  # Split the suite across runners: keep the files whose position matches this
  # shard (round-robin), so all shards together cover the whole suite with no
  # overlap. An empty shard (more shards than files) is valid and runs nothing.
  if bashunit::env::is_shard_enabled; then
    local _shard_index _shard_total
    _shard_index=$(bashunit::env::shard_index)
    _shard_total=$(bashunit::env::shard_total)
    local -a _sharded=()
    local _i=0
    while [ "$_i" -lt "$_BASHUNIT_MAIN_TEST_FILES_COUNT" ]; do
      if [ "$((_i % _shard_total))" -eq "$((_shard_index - 1))" ]; then
        _sharded[${#_sharded[@]}]="${_BASHUNIT_MAIN_TEST_FILES[_i]}"
      fi
      _i=$((_i + 1))
    done
    _BASHUNIT_MAIN_TEST_FILES=("${_sharded[@]+"${_sharded[@]}"}")
    _BASHUNIT_MAIN_TEST_FILES_COUNT=${#_BASHUNIT_MAIN_TEST_FILES[@]}
    bashunit::internal_log "shard" "index:$_shard_index" "total:$_shard_total" "files:$_BASHUNIT_MAIN_TEST_FILES_COUNT"
  fi
}

function bashunit::main::trap_signals() {
  local signal
  for signal in INT TERM HUP; do
    # shellcheck disable=SC2064
    trap "bashunit::runner::is_signal_of_parent $BASH_SUBSHELL || bashunit::main::cleanup $signal" "$signal"
  done
}

function bashunit::main::prepare_run() {
  local filter=$1

  bashunit::main::trap_signals
  bashunit::runner::load_translated_errors

  # Resolve parallel mode once now that --parallel/--no-parallel are parsed, so
  # the per-test is_enabled reads a global instead of re-checking env + OS.
  bashunit::parallel::resolve_enabled

  if bashunit::env::is_parallel_run_enabled && ! bashunit::parallel::is_enabled; then
    printf "%sWarning: Parallel tests are supported on Linux, macOS and Windows, not on %s.%s " \
      "${_BASHUNIT_COLOR_INCOMPLETE}" "${_BASHUNIT_UNAME:-this system}" "${_BASHUNIT_COLOR_DEFAULT}"
    printf "%sFallback using --no-parallel%s\n" "${_BASHUNIT_COLOR_SKIPPED}" "${_BASHUNIT_COLOR_DEFAULT}"
  fi

  if bashunit::parallel::is_enabled; then
    bashunit::parallel::init
  fi

  bashunit::snapshot::start_used_list

  # Builds the allowed-command directory once, in this shell: every test
  # subshell (and every --parallel worker) inherits its path.
  bashunit::sandbox::prepare

  # --list is a query: stdout must be nothing but test ids, so the banner and
  # the seed line are suppressed and the run header never prints.
  if bashunit::env::is_list_enabled; then
    :
  elif bashunit::env::is_tap_stream_enabled; then
    printf "TAP version 13\n"
  elif bashunit::env::is_machine_output_enabled; then
    # They print one document at the end; a banner would precede it.
    :
  else
    bashunit::console_header::print_version_with_env "$filter" "${_BASHUNIT_MAIN_TEST_FILES[@]}"
  fi

  # Resolve the shuffle seed once (generating one if absent) so it can be printed
  # for replay and inherited by parallel test-file subshells.
  if bashunit::env::is_random_order_enabled; then
    if [ -z "${BASHUNIT_SEED:-}" ]; then
      BASHUNIT_SEED=$RANDOM
      export -n BASHUNIT_SEED
    fi
    if ! bashunit::env::is_machine_output_enabled && ! bashunit::env::is_list_enabled; then
      bashunit::console_header::print_random_order_seed "$BASHUNIT_SEED"
    fi
  fi

  if bashunit::env::is_verbose_enabled; then
    if bashunit::env::is_list_enabled; then
      bashunit::main::print_run_settings "$filter" >&2
    else
      bashunit::main::print_run_settings "$filter"
    fi
  fi
}

function bashunit::main::print_run_settings() {
  local filter=$1

  if bashunit::env::is_simple_output_enabled; then
    echo ""
  fi
  printf '%*s\n' "$TERMINAL_WIDTH" '' | bashunit::dependencies::run tr ' ' '#'
  printf "%s\n" "Filter:      ${filter:-None}"
  printf "%s\n" "Total files: ${#_BASHUNIT_MAIN_TEST_FILES[@]}"
  printf "%s\n" "Test files:"
  printf -- "- %s\n" "${_BASHUNIT_MAIN_TEST_FILES[@]}"
  printf '%*s\n' "$TERMINAL_WIDTH" '' | bashunit::dependencies::run tr ' ' '.'
  bashunit::env::print_verbose
  printf '%*s\n' "$TERMINAL_WIDTH" '' | bashunit::dependencies::run tr ' ' '#'
}

function bashunit::main::print_run_results() {
  if bashunit::parallel::is_enabled; then
    wait
  fi

  # Human output, so it must not reach a machine --output stream: under
  # `--parallel --stop-on-failure --output json` this line preceded the
  # document and the result did not parse, and under `--output junit` it
  # displaced the XML declaration. Snapshots strip carriage returns, which is
  # why the leading `\r` never showed up in one -- it is dropped here because
  # the spinner is already erased by the aggregation, where it was drawn.
  if ! bashunit::env::is_machine_output_enabled &&
    { [ "$_BASHUNIT_STOP_REQUESTED" = true ] ||
      { bashunit::parallel::is_enabled && bashunit::parallel::must_stop_on_failure; }; }; then
    if [ "$_BASHUNIT_STOP_REQUESTED" = true ]; then
      printf '\n'
    fi
    printf "%sStop on failure enabled...%s\n" "${_BASHUNIT_COLOR_SKIPPED}" "${_BASHUNIT_COLOR_DEFAULT}"
  fi

  if ! bashunit::env::is_machine_output_enabled; then
    bashunit::console_results::print_failing_tests_and_reset
    bashunit::console_results::print_risky_tests_and_reset
    bashunit::console_results::print_incomplete_tests_and_reset
    bashunit::console_results::print_skipped_tests_and_reset
    bashunit::console_results::print_lookalikes "$_BASHUNIT_RUNNER_LOOKALIKES"
  else
    bashunit::console_results::print_lookalikes "$_BASHUNIT_RUNNER_LOOKALIKES" >&2
  fi
  bashunit::console_results::render_result
  _BASHUNIT_MAIN_EXIT_CODE=$?
}

# Writes one report. A run whose report is missing must not end with 0.
# The writers use echo for the status, because the printf of Bash 3.0 returns 0 when it could
# not write.
# Arguments: $1 - name for the error, $2 - file, $3 - function that writes it,
#            $@ - its arguments behind the file
function bashunit::main::write_report() {
  local name=$1 file=$2 writer=$3
  shift 3
  if ! "$writer" "$file" "$@"; then
    printf "Error: %s could not be written: '%s'.\n" "$name" "$file" >&2
    _BASHUNIT_MAIN_EXIT_CODE=1
    return 1
  fi
}

function bashunit::main::write_reports() {
  # Rows first, and the Markdown summary before print_profile_and_reset below
  # removes the profile records that summary reads.
  bashunit::reports::load_spooled
  bashunit::reports::check_complete || _BASHUNIT_MAIN_EXIT_CODE=1

  # Coverage data is turned into numbers here rather than with the reports
  # below, because the Markdown summary quotes the same percentage and would
  # otherwise read it before the hit records exist — 0% for a covered run.
  if bashunit::env::is_coverage_enabled; then
    # Turn captured xtrace output into hit records (no-op for the trap engine)
    bashunit::coverage::finalize

    # Aggregate per-process coverage data from parallel runs
    if bashunit::parallel::is_enabled; then
      bashunit::coverage::aggregate_parallel
    fi

    bashunit::coverage::precompute_file_stats
  fi

  if [ -n "$BASHUNIT_REPORT_MD" ]; then
    bashunit::main::write_report "Markdown report" "$BASHUNIT_REPORT_MD" bashunit::reports::generate_report_md
  elif bashunit::env::should_append_step_summary; then
    bashunit::reports::append_step_summary
  fi

  # The slowest-tests table is console rendering: it would sit in the middle of
  # a machine format's stdout.
  if bashunit::env::is_profile_enabled && ! bashunit::env::is_machine_output_enabled; then
    bashunit::console_results::print_profile_and_reset
  fi

  local snapshot_output_fd=1
  if bashunit::env::is_machine_output_enabled; then snapshot_output_fd=2; fi
  if bashunit::env::is_snapshot_report_unused_enabled; then
    bashunit::snapshot::report_unused ${_BASHUNIT_MAIN_TEST_FILES[@]+"${_BASHUNIT_MAIN_TEST_FILES[@]}"} \
      >&"$snapshot_output_fd"
  fi

  # Parallel workers record the snapshots they resolved. Prune after aggregation.
  if bashunit::env::is_snapshot_prune_enabled; then
    bashunit::snapshot::prune_unused ${_BASHUNIT_MAIN_TEST_FILES[@]+"${_BASHUNIT_MAIN_TEST_FILES[@]}"} \
      >&"$snapshot_output_fd"
  fi

  # To stdout, not to a file: GitHub reads workflow commands from the job log.
  # After load_spooled so a --parallel run annotates the rows its workers
  # spooled, which the parent would otherwise never have seen.
  if bashunit::env::should_print_gha_annotations; then
    bashunit::reports::print_gha_annotations all
  fi

  if [ -n "$BASHUNIT_LOG_JUNIT" ]; then
    bashunit::main::write_report "JUnit report" "$BASHUNIT_LOG_JUNIT" bashunit::reports::generate_junit_xml
  fi

  if [ -n "$BASHUNIT_LOG_GHA" ]; then
    bashunit::main::write_report "GitHub Actions log" "$BASHUNIT_LOG_GHA" bashunit::reports::generate_gha_log
  fi

  if [ -n "$BASHUNIT_REPORT_HTML" ]; then
    bashunit::main::write_report "HTML report" "$BASHUNIT_REPORT_HTML" bashunit::reports::generate_report_html
  fi

  if [ -n "$BASHUNIT_REPORT_TAP" ]; then
    bashunit::main::write_report "TAP report" "$BASHUNIT_REPORT_TAP" bashunit::reports::generate_report_tap
  fi

  bashunit::main::write_coverage_reports

  if [ -n "$BASHUNIT_REPORT_JSON" ]; then
    bashunit::main::write_report "JSON report" "$BASHUNIT_REPORT_JSON" \
      bashunit::reports::generate_report_json "$_BASHUNIT_MAIN_EXIT_CODE"
  fi

  # The same writers, aimed at stdout instead of a file, so a pipeline needs no
  # temp file. Independent of the --report-* flags: both can be asked for in
  # one run. Only one format can be active, hence the elif.
  if bashunit::env::is_json_output_enabled; then
    bashunit::reports::print_report_json "$_BASHUNIT_MAIN_EXIT_CODE"
  elif bashunit::env::is_junit_output_enabled; then
    bashunit::reports::print_junit_xml
  elif bashunit::env::is_tap_output_enabled && ! bashunit::env::is_tap_stream_enabled; then
    bashunit::reports::print_report_tap
  fi
}

function bashunit::main::write_coverage_reports() {
  # The data behind these reports was computed in write_reports, before the Markdown summary.
  if bashunit::env::is_coverage_enabled; then
    if bashunit::coverage::is_diff_enabled; then
      if bashunit::env::is_machine_output_enabled; then
        # The pass still runs because it resolves the percentage
        # --coverage-min gates on; only its table is dropped, since stdout
        # belongs to the machine format.
        bashunit::coverage::report_diff >/dev/null
      else
        bashunit::coverage::report_diff
      fi
    elif ! bashunit::env::is_machine_output_enabled; then
      bashunit::coverage::report_text
    fi

    if [ -n "$BASHUNIT_COVERAGE_REPORT" ]; then
      if bashunit::main::write_report "Coverage report" "$BASHUNIT_COVERAGE_REPORT" \
        bashunit::coverage::report_lcov; then
        if ! bashunit::env::is_machine_output_enabled && ! bashunit::coverage::is_diff_enabled; then
          echo ""
          echo "Coverage report written to: $BASHUNIT_COVERAGE_REPORT"
        fi
      fi
    fi

    if [ -n "$BASHUNIT_COVERAGE_REPORT_COBERTURA" ]; then
      bashunit::main::write_report "Coverage Cobertura report" "$BASHUNIT_COVERAGE_REPORT_COBERTURA" \
        bashunit::coverage::report_cobertura
    fi

    if [ -n "$BASHUNIT_COVERAGE_REPORT_HTML" ]; then
      bashunit::main::write_report "Coverage HTML report" "$BASHUNIT_COVERAGE_REPORT_HTML" \
        bashunit::coverage::report_html
    fi

    # Check minimum threshold
    if ! bashunit::coverage::check_threshold; then
      _BASHUNIT_MAIN_EXIT_CODE=1
    fi

    bashunit::coverage::cleanup
  fi
}

function bashunit::main::finish_run() {
  if bashunit::parallel::is_enabled; then
    bashunit::parallel::cleanup
  fi

  # Persist this run's failing tests so a later --rerun-failed can replay them.
  bashunit::rerun::persist "$_BASHUNIT_MAIN_EXIT_CODE"

  # The rerun cache is read from the run dir above, so clean up only after it.
  bashunit::env::cleanup_run_output_dir
  trap - EXIT

  bashunit::internal_log "Finished tests" "exit_code:$_BASHUNIT_MAIN_EXIT_CODE"
  if [ "${_BASHUNIT_WATCH_CALLER:-}" = "$PPID" ]; then
    # A completed run returns control to its watcher, including when tests failed.
    exit 0
  fi
  exit $_BASHUNIT_MAIN_EXIT_CODE
}

function bashunit::main::exec_benchmarks() {
  local filter=$1
  shift

  # Bash 3.0 compatible: collect files into array
  local bench_files
  local bench_files_count=0
  local _line
  while IFS= read -r _line; do
    [ -z "$_line" ] && continue
    bench_files[bench_files_count]="$_line"
    bench_files_count=$((bench_files_count + 1))
  done < <(bashunit::helper::load_bench_files "$@")

  bashunit::internal_log "exec_benchmarks" "filter:$filter" "files:${bench_files[*]:-}"

  if [ "$bench_files_count" -eq 0 ]; then
    printf "%sError: At least one file path is required.%s\n" "${_BASHUNIT_COLOR_FAILED}" "${_BASHUNIT_COLOR_DEFAULT}"
    bashunit::console_header::print_help
    exit 1
  fi

  bashunit::main::trap_signals
  bashunit::console_header::print_version_with_env "$filter" "${bench_files[@]}"

  bashunit::runner::load_translated_errors
  bashunit::runner::load_bench_files "$filter" "${bench_files[@]}"

  # Missing paths and files without bench_ functions must fail as empty runs,
  # matching test, instead of reporting success without measurements.
  if [ "${#_BASHUNIT_BENCH_NAMES[@]}${#_BASHUNIT_BENCH_FAILED_NAMES[@]}" = 00 ] &&
    [ "$_BASHUNIT_TESTS_SKIPPED" -eq 0 ]; then
    printf "\n%s%s%s\n" "$_BASHUNIT_COLOR_RETURN_ERROR" " No benchmarks found " \
      "$_BASHUNIT_COLOR_DEFAULT"
    exit 1
  fi

  bashunit::benchmark::print_results
  bashunit::benchmark::print_failures
  bashunit::benchmark::check_thresholds || _BASHUNIT_MAIN_EXIT_CODE=1

  # After the table, so a writer failure cannot swallow the results a human
  # was going to read anyway.
  if [ -n "${BASHUNIT_BENCH_REPORT_JSON:-}" ]; then
    bashunit::main::write_report "JSON report" "$BASHUNIT_BENCH_REPORT_JSON" bashunit::benchmark::report_json
  fi
  if [ -n "${BASHUNIT_BENCH_REPORT_JUNIT:-}" ]; then
    bashunit::main::write_report "JUnit report" "$BASHUNIT_BENCH_REPORT_JUNIT" bashunit::benchmark::report_junit
  fi

  # Recording the new baseline before comparing against the old one: a run
  # meant to refresh the reference should write it whatever the verdict.
  if [ -n "${BASHUNIT_BENCH_BASELINE_UPDATE:-}" ]; then
    bashunit::main::write_report "Baseline" "$BASHUNIT_BENCH_BASELINE_UPDATE" bashunit::benchmark::report_json
  fi

  if [ -n "${BASHUNIT_BENCH_BASELINE:-}" ]; then
    bashunit::benchmark::baseline_load "$BASHUNIT_BENCH_BASELINE"
    if ! bashunit::benchmark::baseline_compare "${BASHUNIT_BENCH_BASELINE_TOLERANCE:-10}"; then
      exit 1
    fi
  fi

  # A file that failed to source, or whose set_up_before_script failed, is
  # recorded as a failure and printed -- but the exit code consulted only "no
  # benchmarks found" and the baseline gate, so a failure alongside a file that
  # did run left the run green. The error reached the human reading the log and
  # never reached CI, which is the worst of the two.
  if [ "$(bashunit::state::get_tests_failed)" -gt 0 ] || [ "$_BASHUNIT_MAIN_EXIT_CODE" -ne 0 ]; then
    exit 1
  fi

  bashunit::internal_log "Finished benchmarks"
}

function bashunit::main::cleanup() {
  local signal="${1:-INT}"
  # Reset handled signals before user teardown so a second signal can interrupt it.
  trap - INT TERM HUP
  set +e
  if bashunit::runner::defer_until_file_teardown_ends "bashunit::main::cleanup $signal"; then
    return 0
  fi
  _BASHUNIT_RUN_INTERRUPTED=true
  # In a file hook, this runs with its redirects and with an ERR trap that would
  # return from here before the exit below.
  bashunit::env::recover_from_file_code || true
  bashunit::env::leave_file_code
  if [ "$signal" = INT ]; then
    printf "%sCaught Ctrl-C, killing all child processes...%s\n" \
      "${_BASHUNIT_COLOR_SKIPPED}" "${_BASHUNIT_COLOR_DEFAULT}"
  else
    printf "%sCaught SIG%s, killing all child processes...%s\n" \
      "${_BASHUNIT_COLOR_SKIPPED}" "$signal" "${_BASHUNIT_COLOR_DEFAULT}"
  fi
  # A run that is over has deleted it.
  if [ -d "$_BASHUNIT_RUN_OUTPUT_DIR" ] && bashunit::env::ensure_run_output_dir; then
    : >"$_BASHUNIT_RUN_OUTPUT_DIR/interrupted"
  fi
  # The tests first, so that their tear_down runs before the one of the file, as in a normal
  # run. Before the temp-file sweep, so a hook reading a bashunit::temp_file still finds it.
  bashunit::runner::stop_active_test
  bashunit::runner::stop_file_workers
  bashunit::runner::run_interrupted_file_teardown
  # What is left of the child processes of this script, also what ignores the signal
  bashunit::runner::stop_test_processes tree "$(jobs -pr)"
  bashunit::dependencies::run pkill -P $$
  bashunit::runner::wait_for_jobs_in_handler
  bashunit::cleanup_script_temp_files
  if bashunit::parallel::is_enabled; then
    bashunit::parallel::cleanup
  fi
  bashunit::env::cleanup_run_output_dir
  # `bashunit watch` goes on after any other code.
  [ "${_BASHUNIT_WATCH_CALLER:-}" != "$PPID" ] || exit 130
  exit 1
}
