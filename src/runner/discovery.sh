#!/usr/bin/env bash

# The ERR trap the current file asked to extend into functions, as `trap -p`
# prints it. Empty for almost every file.
_BASHUNIT_RUNNER_FILE_ERR_TRAP=""

_BASHUNIT_RUNNER_SOURCE_STATUS_OUT=0

# Arguments: $1 - the status that sourcing the file ended with,
#            $2 - the file that took its stderr
function bashunit::runner::finish_loading_file() {
  _BASHUNIT_RUNNER_SOURCE_STATUS_OUT=$1
  bashunit::env::leave_file_code
  if bashunit::env::file_code_failed_an_assertion; then
    _BASHUNIT_RUNNER_SOURCE_STATUS_OUT=1
    printf "%s\n" "An assertion outside its functions failed." >>"$2"
  elif [ -s "$2" ] && bashunit::runner::has_usage_error "$(<"$2")"; then
    _BASHUNIT_RUNNER_SOURCE_STATUS_OUT=1
  fi
  # stdout holds nothing but the list.
  if bashunit::env::is_list_enabled && [ -s "$_BASHUNIT_RUNNER_SOURCE_OUT_FILE_OUT" ]; then
    "$CAT" "$_BASHUNIT_RUNNER_SOURCE_OUT_FILE_OUT" >&2
  fi
}

# Reads the worker_stderr_* locals of load_test_files through dynamic scope.
function bashunit::runner::replay_worker_stderr() {
  local i=0
  while [ "$i" -lt "$worker_stderr_count" ]; do
    if [ -s "${worker_stderr_paths[i]:-}" ]; then
      bashunit::console_results::print_worker_stderr \
        "${worker_stderr_owners[i]:-}" "${worker_stderr_paths[i]:-}"
    fi
    i=$((i + 1))
  done
}

# A file worker that was killed took the tests with it that it had not started. The
# markers are next to the results, because a test can delete the run directory.
function bashunit::runner::report_killed_file_workers() {
  local i=0
  while [ "$i" -lt "$worker_stderr_count" ]; do
    if [ ! -f "$TEMP_DIR_PARALLEL_TEST_SUITE/$i.ended" ]; then
      bashunit::runner::record_file_hook_failure worker "${worker_stderr_owners[i]}" \
        "The process that ran this file ended too early. It was killed, or a hook called exec." 1 true || true
    fi
    i=$((i + 1))
  done
}

_BASHUNIT_RUNNER_FOUND_TESTS=false

# Arguments: $1 - filter, $2 - tag filter
function bashunit::runner::begin_selection() {
  # Carried to the summary so an empty selection can explain itself: the filter
  # is a local of the caller, and the report renders long after this returns.
  _BASHUNIT_ACTIVE_FILTER="$1"
  _BASHUNIT_ACTIVE_TAG_FILTER="$2"
  # The header has counted the tests, which is not a run.
  _BASHUNIT_SELECTION_STATES=()
  _BASHUNIT_RUNNER_FOUND_TESTS=false
  _BASHUNIT_CACHED_ALL_FUNCTIONS=""
}

# Writes the test functions of a file that was just loaded into
# _BASHUNIT_RUNNER_FUNCTIONS_FOR_SCRIPT_OUT, and those of them that the names given on
# the command line leave into _BASHUNIT_HELPER_FUNCTIONS_TO_RUN_OUT.
# Arguments: $1 - test file, $2 - filter
function bashunit::runner::select_functions_to_slot() {
  # The prefix keeps the framework's own ~800 functions out of the shell loops.
  bashunit::runner::functions_for_script_to_slot "$1" "$(compgen -A function test_ || true)"
  bashunit::helper::count_loaded_selections
  bashunit::helper::get_functions_to_run_to_slot "test" "$2" "$_BASHUNIT_RUNNER_FUNCTIONS_FOR_SCRIPT_OUT"
  # The summary of an empty run suggests one of them.
  if [ "$_BASHUNIT_RUNNER_FOUND_TESTS" != true ]; then
    _BASHUNIT_CACHED_ALL_FUNCTIONS="$_BASHUNIT_CACHED_ALL_FUNCTIONS $_BASHUNIT_RUNNER_FUNCTIONS_FOR_SCRIPT_OUT"
  fi
}

# Fails for a path such as `a_test.sh::test_typo` that matches no test while others
# do. When nothing runs at all, the summary explains it.
function bashunit::runner::report_unmatched_selections() {
  local i=0 path message
  while [ "$i" -lt "${#_BASHUNIT_SELECTION_PATHS[@]}" ]; do
    if bashunit::helper::is_unmatched_selection "$i"; then
      path=${_BASHUNIT_SELECTION_PATHS[i]}
      if [ "$_BASHUNIT_RUNNER_FOUND_TESTS" != true ]; then
        _BASHUNIT_ACTIVE_FILTER=${_BASHUNIT_ACTIVE_FILTER:-${path#*::}}
        return 0
      fi
      message="No test matches '$path'"
      if bashunit::env::is_list_enabled; then
        _BASHUNIT_LIST_INCOMPLETE=true
        printf "%sError: %s%s\n" "$_BASHUNIT_COLOR_FAILED" "$message" "$_BASHUNIT_COLOR_DEFAULT" >&2
      else
        bashunit::runner::record_file_hook_failure selection "${path%%::*}" "$message" 1 true
      fi
    fi
    i=$((i + 1))
  done
}

function bashunit::runner::load_test_files() {
  local filter=$1
  local tag_filter="${2:-}"
  local exclude_tag_filter="${3:-}"
  bashunit::runner::begin_selection "$filter" "$tag_filter"
  shift 3
  local IFS=$' \t\n'
  local -a files
  files=("$@")
  local -a scripts_ids=()
  local scripts_ids_count=0
  local -a worker_stderr_paths=()
  local -a worker_stderr_owners=()
  local worker_stderr_count=0

  bashunit::runner::order_test_files "${files[@]+"${files[@]}"}"
  files=("${_BASHUNIT_RUNNER_ORDERED_FILES[@]+"${_BASHUNIT_RUNNER_ORDERED_FILES[@]}"}")

  bashunit::runner::sync_coverage_flag

  bashunit::runner::init_coverage_for_files "${files[@]+"${files[@]}"}"

  # A bootstrap's ERR trap applies to every file, a file's own only to itself. A
  # file hook, and `set_up`, replace either one.
  local bootstrap_err_trap=""
  case "$-" in *E*) bootstrap_err_trap=$(trap -p ERR) ;; esac

  local test_file source_err_file source_status
  for test_file in "${files[@]+"${files[@]}"}"; do
    if [ "${_BASHUNIT_STOP_REQUESTED:-false}" = true ]; then
      break
    fi
    if [ ! -f "$test_file" ]; then
      continue
    fi
    bashunit::runner::begin_test_file "$test_file"
    source_err_file=$_BASHUNIT_RUNNER_SOURCE_ERR_FILE_OUT
    trap - ERR
    if [ -n "$bootstrap_err_trap" ]; then
      set -E
      eval "$bootstrap_err_trap"
    fi
    # Sourced here, not in a helper: a test file's top-level `declare` and its
    # view of "$@" are scoped to the function that sources it.
    if bashunit::env::is_list_enabled; then
      bashunit::env::enter_file_code loading "$test_file" "$source_err_file" files
      # shellcheck source=/dev/null
      source "$test_file" >"$_BASHUNIT_RUNNER_SOURCE_OUT_FILE_OUT" 2>"$source_err_file"
    else
      bashunit::env::enter_file_code loading "$test_file" "$source_err_file" stderr
      # shellcheck source=/dev/null
      source "$test_file" 2>"$source_err_file"
    fi
    bashunit::runner::finish_loading_file $? "$source_err_file"
    source_status=$_BASHUNIT_RUNNER_SOURCE_STATUS_OUT
    # With errtrace on, that trap would fire on the runner's own commands too.
    # execute_test_body sets it again for the test.
    _BASHUNIT_RUNNER_FILE_ERR_TRAP=""
    case "$-" in *E*) _BASHUNIT_RUNNER_FILE_ERR_TRAP=$(trap -p ERR) ;; esac
    # A sourced test file can enable strict options in this shell. Reset the
    # runner's set +euo invariant so a later failure cannot abort the suite before
    # its summary. execute_test_body applies strictness per test.
    set +Eeuo pipefail
    bashunit::runner::run_test_file "$test_file" "$filter" "$tag_filter" "$exclude_tag_filter" \
      "$source_err_file" "$source_status"
  done
  bashunit::runner::report_unmatched_selections
  if bashunit::runner::should_find_lookalikes "$filter" "$tag_filter"; then
    bashunit::runner::find_lookalikes "${files[@]+"${files[@]}"}"
  fi

  # A listing dispatched no worker, so there is nothing to wait for and no
  # result file to aggregate -- and aggregating an empty per-script dir prints
  # "No tests found" into what must be a clean list of ids.
  if bashunit::parallel::is_enabled && ! bashunit::env::is_list_enabled; then
    wait
    local spinner_pid=""
    if [ -t 1 ] &&
      ! bashunit::env::is_no_progress_enabled &&
      ! bashunit::env::is_machine_output_enabled; then
      bashunit::runner::spinner &
      spinner_pid=$!
    fi
    bashunit::state::aggregate_parallel_results "$TEMP_DIR_PARALLEL_TEST_SUITE"
    if [ -n "$spinner_pid" ]; then
      disown "$spinner_pid" 2>/dev/null || true
      kill "$spinner_pid" 2>/dev/null || true
      printf "\r  \r"
    fi

    bashunit::runner::report_killed_file_workers
    bashunit::runner::replay_worker_stderr

    local script_id
    for script_id in "${scripts_ids[@]+"${scripts_ids[@]}"}"; do
      export BASHUNIT_CURRENT_SCRIPT_ID="${script_id}"
      bashunit::cleanup_script_temp_files
    done
  fi
}

_BASHUNIT_RUNNER_ORDERED_FILES=()

# Orders the test files in "$@" for --order-by defects or random order, writing
# the result to _BASHUNIT_RUNNER_ORDERED_FILES.
function bashunit::runner::order_test_files() {
  local -a files
  files=("$@")

  # --order-by defects: files holding last run's failures go first. The cache is
  # only read here, never used to drop a file, so the full suite still runs.
  if bashunit::env::is_defects_order_enabled; then
    bashunit::rerun::load
    local -a _defect_files=()
    local _defect_file
    while IFS= read -r _defect_file; do
      [ -n "$_defect_file" ] && _defect_files[${#_defect_files[@]}]=$_defect_file
    done < <(bashunit::rerun::order_files "${files[@]+"${files[@]}"}")
    files=("${_defect_files[@]+"${_defect_files[@]}"}")
  fi

  # Randomize file execution order (deterministic for the resolved seed).
  if bashunit::env::is_random_order_enabled; then
    local -a _shuffled_files=()
    local _sf
    while IFS= read -r _sf; do
      [ -n "$_sf" ] && _shuffled_files[${#_shuffled_files[@]}]=$_sf
    done < <(printf '%s\n' "${files[@]+"${files[@]}"}" | bashunit::math::shuffle "$(bashunit::env::seed)")
    files=("${_shuffled_files[@]+"${_shuffled_files[@]}"}")
  fi

  _BASHUNIT_RUNNER_ORDERED_FILES=("${files[@]+"${files[@]}"}")
}


function bashunit::runner::init_coverage_for_files() {
  # Initialize coverage tracking if enabled
  if [ "$_BASHUNIT_COVERAGE_ON" = 1 ]; then
    # Auto-discover coverage paths if not explicitly set
    if [ -z "$BASHUNIT_COVERAGE_PATHS" ]; then
      BASHUNIT_COVERAGE_PATHS=$(bashunit::coverage::auto_discover_paths "$@")
      # Fallback: if auto-discovery yields no paths, track the src/ folder
      if [ -z "$BASHUNIT_COVERAGE_PATHS" ]; then
        BASHUNIT_COVERAGE_PATHS="src/"
      fi
    fi
    bashunit::coverage::init
  fi
}

_BASHUNIT_RUNNER_SOURCE_ERR_FILE_OUT=""
_BASHUNIT_RUNNER_SOURCE_OUT_FILE_OUT=""

# Readies the run state for one test file and names where its source errors
# go, in _BASHUNIT_RUNNER_SOURCE_ERR_FILE_OUT. Writes the caller's scripts_ids
# by name: load_test_files reads it once the loop ends.
function bashunit::runner::begin_test_file() {
  local test_file=$1

  unset BASHUNIT_CURRENT_TEST_ID
  bashunit::helper::generate_id "${test_file}"
  export BASHUNIT_CURRENT_SCRIPT_ID="$_BASHUNIT_HELPER_ID_OUT"
  scripts_ids[scripts_ids_count]="${BASHUNIT_CURRENT_SCRIPT_ID}"
  scripts_ids_count=$((scripts_ids_count + 1))
  _BASHUNIT_RUNNER_FILE_SLOT=$scripts_ids_count
  _BASHUNIT_REPORTS_FILE_ORDINAL=$((_BASHUNIT_REPORTS_FILE_ORDINAL + 1))
  _BASHUNIT_REPORTS_CONTROL_RECORD_ORDINAL=0
  _BASHUNIT_RUNNER_RESULT_ORDINAL=0
  bashunit::runner::forget_missing_function
  bashunit::helper::select_file "$test_file"
  bashunit::internal_log "Loading file" "$test_file"
  # Files are sourced sequentially in load_test_files (parallel workers fork after),
  # so a fixed path in the run dir is safe: `2>` truncates it per file and the
  # run-dir cleanup removes it, saving a mktemp and an rm fork per file.
  local source_err_file="$_BASHUNIT_RUN_OUTPUT_DIR/source_err"
  # Restore scratch storage before redirecting, so redirect errors cannot look
  # like source failures. If restoration fails, discard the capture.
  if ! bashunit::env::ensure_run_output_dir; then
    source_err_file=/dev/null
  fi
  _BASHUNIT_RUNNER_SOURCE_ERR_FILE_OUT=$source_err_file
  _BASHUNIT_RUNNER_SOURCE_OUT_FILE_OUT=${source_err_file/%source_err/source_out}
}

# Filters and runs one test file that load_test_files has just sourced. Writes
# the caller's worker_stderr_* arrays by name: load_test_files reads them once
# the loop ends.
function bashunit::runner::run_test_file() {
  local test_file=$1
  local filter=$2
  local tag_filter=$3
  local exclude_tag_filter=$4
  local source_err_file=$5
  local source_status=$6
  local source_err
  source_err=""
  if [ -s "$source_err_file" ]; then
    source_err="$(cat "$source_err_file")"
  fi
  # A non-zero source status, or a syntax-error line on stderr, means the file
  # failed to load. Match the captured stderr with `case` (no grep fork).
  local source_failed=false
  if [ "$source_status" -ne 0 ]; then
    source_failed=true
  else
    case "$source_err" in
    *"syntax error"* | *"unexpected EOF"*) source_failed=true ;;
    esac
  fi
  if [ "$source_failed" = true ]; then
    local message="$source_err"
    if [ -z "$message" ]; then
      # File size distinguishes empty or truncated input from a parsed file whose
      # final command returned non-zero without stderr.
      local source_bytes="unknown"
      if [ -f "$test_file" ]; then
        source_bytes=$(bashunit::io::file_size "$test_file")
      fi
      message="Failed to source '$test_file' (exit $source_status, $source_bytes bytes, no stderr)"
    fi
    bashunit::runner::record_load_failure "$test_file" "$message"
    bashunit::runner::clean_set_up_and_tear_down_after_script
    # Unconditional, unlike the sweeps further down: the file dispatched no
    # worker, and --parallel --list never reaches the end-of-run sweep that
    # would otherwise own its ids.
    bashunit::cleanup_script_temp_files
    bashunit::runner::restore_workdir
    return 0
  fi
  # Check if any tests match the filter before rendering header or running hooks
  bashunit::runner::select_functions_to_slot "$test_file" "$filter"
  local functions_for_script=$_BASHUNIT_HELPER_FUNCTIONS_TO_RUN_OUT
  # All of them are unset once the file has been processed, whatever subset runs.
  local _script_fns_to_clean=$_BASHUNIT_RUNNER_FUNCTIONS_FOR_SCRIPT_OUT
  # Apply tag filtering to the early check as well
  if [ -n "$tag_filter" ] || [ -n "$exclude_tag_filter" ]; then
    bashunit::helper::build_tags_map "$test_file"
    local _early_filtered=""
    local _early_fn
    for _early_fn in $functions_for_script; do
      bashunit::helper::tags_for_function "$_early_fn"
      if bashunit::helper::function_matches_tags "$_BASHUNIT_TAGS_OUT" "$tag_filter" "$exclude_tag_filter"; then
        _early_filtered="$_early_filtered $_early_fn"
      fi
    done
    functions_for_script="${_early_filtered# }"
  fi
  # Replay filtering: keep only the functions recorded as failing last run.
  if bashunit::rerun::is_enabled && bashunit::rerun::has_entries; then
    functions_for_script=$(bashunit::rerun::filter_functions "$test_file" "$functions_for_script")
  fi
  if [ -z "$functions_for_script" ]; then
    bashunit::runner::clean_script_test_functions "$_script_fns_to_clean"
    bashunit::runner::clean_set_up_and_tear_down_after_script
    bashunit::runner::restore_workdir
    return 0
  fi
  _BASHUNIT_RUNNER_FOUND_TESTS=true
  # --list stops here: every selection step has been applied, and nothing
  # below this point can run without producing side effects.
  if bashunit::env::is_list_enabled; then
    bashunit::runner::list_functions "$test_file" "$functions_for_script"
    bashunit::runner::clean_script_test_functions "$_script_fns_to_clean"
    bashunit::runner::clean_set_up_and_tear_down_after_script
    bashunit::runner::restore_workdir
    return 0
  fi
  # Render header BEFORE set_up_before_script so user sees activity immediately
  bashunit::runner::render_running_file_header "$test_file"
  # Call hook directly (not with `if !`) to preserve errexit behavior inside the hook
  bashunit::runner::run_set_up_before_script "$test_file"
  local setup_before_script_status=$?
  if [ $setup_before_script_status -ne 0 ]; then
    # Count the test functions that couldn't run due to set_up_before_script
    # failure and add them as failed (minus 1 since the hook failure already
    # counts as 1). Use this file's own function list — scanning the cached
    # ALL-functions set would also count fns left over from earlier files
    # and inflate the totals.
    if [ -n "$functions_for_script" ]; then
      # Bash 3.0 compatible: separate declaration and assignment for arrays
      local functions_to_run
      # shellcheck disable=SC2206
      functions_to_run=($functions_for_script)
      local additional_failures=$((${#functions_to_run[@]} - 1))
      local i
      for ((i = 0; i < additional_failures; i++)); do
        bashunit::state::add_tests_failed
      done
    fi
    # Setup may have acquired resources before it failed. Pair every setup
    # invocation with teardown, as the per-test lifecycle already does.
    bashunit::runner::run_tear_down_after_script "$test_file"
    # Same cleanup as the success path: without it the file's test functions
    # leak into the next iteration's counts and the main shell.
    bashunit::runner::clean_script_test_functions "$_script_fns_to_clean"
    bashunit::runner::clean_set_up_and_tear_down_after_script
    if ! bashunit::parallel::is_enabled; then
      bashunit::cleanup_script_temp_files
    fi
    bashunit::runner::restore_workdir
    return 0
  fi
  local _cached_fns="$functions_for_script"
  # Check duplicates before parallel dispatch so failures reach parent state.
  # State written inside the background worker cannot affect the summary.
  bashunit::helper::check_duplicate_functions "$test_file" || true
  # Non-zero only when a malformed annotation aborted the file before any test
  # ran; the loop settles the file below and then honours the abort.
  local file_status=0
  if bashunit::parallel::is_enabled; then
    bashunit::runner::wait_for_job_slot
    # Capture worker stderr for replay after progress output to keep diagnostics
    # readable and consistent with sequential runs.
    local _worker_stderr="${WORKER_STDERR_OUTPUT_PREFIX}.${worker_stderr_count}"
    worker_stderr_paths[worker_stderr_count]="$_worker_stderr"
    worker_stderr_owners[worker_stderr_count]="$test_file"
    worker_stderr_count=$((worker_stderr_count + 1))
    # Run file teardown inside the worker, after its per-test workers finish,
    # so the parent cannot remove fixtures while tests are still reading them.
    {
      # Ctrl-C reaches this frame as the SIGTERM main::cleanup pkills it with,
      # and this is the only frame holding this file's hook.
      bashunit::runner::set_file_worker_traps "$TEMP_DIR_PARALLEL_TEST_SUITE/$((worker_stderr_count - 1)).ended"
      # A group per test, so the handler above can signal a body subshell
      # together with the command it is blocked on. Same reason and same idiom
      # as run_with_timeout's watchdog.
      set -m
      # An annotation abort is already recorded on both channels. This shell keeps
      # errexit off so teardown still runs. Do not wrap the call in ||, which makes
      # Bash suppress errexit in every function and subshell it calls, including a
      # set_up hook that must abort on failure.
      bashunit::runner::call_test_functions "$test_file" "$_cached_fns"
      # Settles the debt the parent recorded before dispatch, so a signal that
      # lands from here on cannot run the hook a second time.
      _BASHUNIT_FILE_TEARDOWN_PENDING=""
      bashunit::runner::run_tear_down_after_script "$test_file"
      # A hook failure recorded in here dies with the subshell, so
      # publish it the way a test publishes its result. Reads $? directly, so
      # nothing may come between it and the call above.
      bashunit::runner::end_file_worker "$?" "$test_file"
    } 2>"$_worker_stderr" &
  else
    # Read after, never `call_test_functions || file_status=$?`: a command on
    # the left of `||` runs with errexit ignored, and bash carries that down
    # into every function and subshell it calls. The `set -e` that aborts a
    # failing set_up stopped firing, so a broken hook passed on bash 5.
    bashunit::runner::call_test_functions "$test_file" "$_cached_fns"
    file_status=$?
    if [ "${_BASHUNIT_STOP_REQUESTED:-false}" = true ]; then
      bashunit::runner::run_pending_file_teardown
    else
      bashunit::runner::run_tear_down_after_script "$test_file"
    fi
  fi
  # The sequential hook is complete. Parallel teardown belongs to the worker.
  _BASHUNIT_FILE_TEARDOWN_PENDING=""
  bashunit::runner::clean_script_test_functions "$_script_fns_to_clean"
  bashunit::runner::clean_set_up_and_tear_down_after_script
  if ! bashunit::parallel::is_enabled; then
    bashunit::cleanup_script_temp_files
  fi
  bashunit::internal_log "Finished file" "$test_file"
  bashunit::runner::restore_workdir
  # Invalid annotations abort after file teardown, before settings could run a
  # different test than requested.
  if [ "$file_status" -ne 0 ]; then
    exit "$file_status"
  fi
}

_BASHUNIT_RUNNER_FUNCTIONS_FOR_SCRIPT_OUT=""

function bashunit::runner::functions_for_script() {
  bashunit::runner::functions_for_script_to_slot "$@"
  if [ -n "$_BASHUNIT_RUNNER_FUNCTIONS_FOR_SCRIPT_OUT" ]; then
    echo "$_BASHUNIT_RUNNER_FUNCTIONS_FOR_SCRIPT_OUT"
  fi
}

function bashunit::runner::functions_for_script_to_slot() {
  local script="$1"
  local all_fn_names="$2"

  _BASHUNIT_RUNNER_FUNCTIONS_FOR_SCRIPT_OUT=""
  # Without names, `declare -F` lists every function in the shell.
  if [ -z "$all_fn_names" ]; then
    return 0
  fi

  local declarations
  # shellcheck disable=SC2086
  declarations=$(bashunit::helper::function_places "$script" $all_fn_names)

  # Keep the functions defined in this script, insertion-sorted by definition
  # line. Pure bash: the old `awk | sort | awk` pipeline cost three forks and
  # ran twice per file, while a file's function list is small (tens of names).
  local -a fns=()
  local -a fn_lines=()
  local count=0
  local name line file i
  while read -r name line file; do
    [ "$file" = "$script" ] || continue
    i=$count
    while [ "$i" -gt 0 ] && [ "${fn_lines[i - 1]}" -gt "$line" ]; do
      fns[i]=${fns[i - 1]}
      fn_lines[i]=${fn_lines[i - 1]}
      i=$((i - 1))
    done
    fns[i]=$name
    fn_lines[i]=$line
    count=$((count + 1))
  done <<EOF
$declarations
EOF

  local IFS=$'\n'
  _BASHUNIT_RUNNER_FUNCTIONS_FOR_SCRIPT_OUT="${fns[*]:-}"
}
