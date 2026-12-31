#!/usr/bin/env bash

function bashunit::runner::load_bench_files() {
  local filter=$1
  shift
  local IFS=$' \t\n'
  local -a files
  files=("$@")
  bashunit::doubles::remember_bootstrap
  bashunit::dependencies::remember_path

  local bench_file
  for bench_file in "${files[@]+"${files[@]}"}"; do
    [ -f "$bench_file" ] || continue
    unset BASHUNIT_CURRENT_TEST_ID
    bashunit::helper::generate_id "${bench_file}"
    export BASHUNIT_CURRENT_SCRIPT_ID="$_BASHUNIT_HELPER_ID_OUT"
    # Reject sourcing errors so a partially parsed benchmark file cannot pass.
    local source_err_file source_err source_status
    source_err_file="$_BASHUNIT_RUN_OUTPUT_DIR/bench_source_err"
    : >"$source_err_file" 2>/dev/null || source_err_file=/dev/null
    _BASHUNIT_RUNNER_LOAD_ERROR=""
    trap 'bashunit::runner::note_load_error $? "${BASH_SOURCE[0]}" "$LINENO"' ERR
    bashunit::env::enter_file_code loading "$bench_file" "$source_err_file" stdout
    # As in load_test_files.
    # shellcheck source=/dev/null
    { source "$bench_file" 2>"$source_err_file" >&"$_BASHUNIT_ENV_FILE_CODE_STDOUT"; } >&2
    bashunit::runner::finish_loading_file $? "$source_err_file"
    source_status=$_BASHUNIT_RUNNER_SOURCE_STATUS_OUT
    # Reset the loop's shell-mode invariant; a bench file may set -euo at top
    # level and sourcing runs that in this shell (see the test loop).
    set +euo pipefail

    source_err=""
    if [ -s "$source_err_file" ]; then
      source_err="$(<"$source_err_file")"
    fi
    if [ "$source_status" -ne 0 ]; then
      local message="$source_err"
      if [ -z "$message" ]; then
        message="Failed to source '$bench_file' (exit $source_status)"
      fi
      bashunit::runner::record_file_hook_failure "source" "$bench_file" "$message" 1 true
      bashunit::runner::clean_file_hooks_and_doubles
      bashunit::cleanup_script_temp_files
      bashunit::runner::restore_workdir
      continue
    fi
    # Update function cache after sourcing new bench file (compgen is a builtin)
    _BASHUNIT_CACHED_ALL_FUNCTIONS=$(compgen -A function bench_ || true)
    # Call hook directly (not with `if !`) to preserve errexit behavior inside the hook
    bashunit::runner::run_set_up_before_script "$bench_file"
    local setup_before_script_status=$?
    if [ $setup_before_script_status -ne 0 ]; then
      # Count the bench functions that couldn't run due to set_up_before_script failure
      # and add them as failed (minus 1 since the hook failure already counts as 1)
      local filtered_functions
      filtered_functions=$(bashunit::helper::get_functions_to_run "bench" "$filter" "$_BASHUNIT_CACHED_ALL_FUNCTIONS")
      if [ -n "$filtered_functions" ]; then
        # Bash 3.0 compatible: separate declaration and assignment for arrays
        local functions_to_run
        # shellcheck disable=SC2206
        functions_to_run=($filtered_functions)
        local additional_failures=$((${#functions_to_run[@]} - 1))
        local i
        for ((i = 0; i < additional_failures; i++)); do
          bashunit::state::add_tests_failed
        done
      fi
      # Setup may have acquired resources before it failed. Pair every setup
      # invocation with teardown, as the per-test lifecycle already does.
      bashunit::runner::run_tear_down_after_script "$bench_file"
      bashunit::runner::clean_file_hooks_and_doubles
      bashunit::cleanup_script_temp_files
      bashunit::runner::restore_workdir
      continue
    fi
    local bench_status=0
    if [ "$_BASHUNIT_FILE_SKIPPED" = true ]; then
      bashunit::console_results::print_skipped_test "$bench_file" "$_BASHUNIT_HOOK_SKIP_REASON"
      bashunit::state::add_tests_skipped
    else
      bashunit::runner::call_bench_functions "$bench_file" "$filter"
      bench_status=$?
    fi
    bashunit::runner::run_tear_down_after_script "$bench_file"
    bashunit::runner::clean_file_hooks_and_doubles
    bashunit::cleanup_script_temp_files
    bashunit::runner::restore_workdir
    # Invalid annotations abort after file teardown, before settings could measure
    # a different benchmark than requested.
    if [ "$bench_status" -ne 0 ]; then
      exit "$bench_status"
    fi
  done
}

function bashunit::runner::call_bench_functions() {
  local script="$1"
  local filter="$2"
  local IFS=$' \t\n'
  local prefix="bench"

  # Use cached function names for better performance
  local filtered_functions
  filtered_functions=$(bashunit::helper::get_functions_to_run \
    "$prefix" "$filter" "$_BASHUNIT_CACHED_ALL_FUNCTIONS")
  local -a functions_to_run=()
  local functions_to_run_count=0
  local _fn
  while IFS= read -r _fn; do
    [ -z "$_fn" ] && continue
    functions_to_run[functions_to_run_count]="$_fn"
    functions_to_run_count=$((functions_to_run_count + 1))
  done < <(bashunit::runner::functions_for_script "$script" "$filtered_functions")

  if [ "$functions_to_run_count" -le 0 ]; then
    return
  fi

  if bashunit::env::is_bench_mode_enabled; then
    bashunit::runner::render_running_file_header "$script"
  fi

  local fn_name bench_function_status
  for fn_name in "${functions_to_run[@]+"${functions_to_run[@]}"}"; do
    # Capture separately so a malformed annotation aborts the run: the exit
    # status of a $(...) inside `read <<<` is otherwise discarded.
    local parsed_annotations
    parsed_annotations=$(bashunit::benchmark::parse_annotations "$fn_name" "$script") || return 1
    read -r revs its max_ms <<<"$parsed_annotations"
    bashunit::benchmark::run_function "$fn_name" "$revs" "$its" "$max_ms" "$script"
    bench_function_status=$?
    if [ "$bench_function_status" -ne 0 ]; then
      bashunit::benchmark::add_failure "$fn_name" "$script" "$bench_function_status"
      bashunit::runner::record_file_hook_failure "$fn_name" "$script" "" "$bench_function_status" false \
        "The benchmark failed with exit code $bench_function_status"
    fi
    unset -v fn_name
  done

  if ! bashunit::env::is_simple_output_enabled; then
    echo ""
  fi
}
