#!/usr/bin/env bash

# Aggregating per-test result files after a --parallel run.

##
# Folds every parallel worker's `.result` payload back into this shell's
# counters and assertion totals.
#
# Lives here rather than in parallel.sh because it decodes the very payload
# `bashunit::state::export_subshell_context` writes: keeping the encoder and the
# decoder in one module removes the parallel.sh <-> state.sh call cycle and stops
# the format from being described in two places.
#
# Arguments: $1 - the run's parallel temp directory
##
function bashunit::state::aggregate_parallel_results() {
  local temp_dir_parallel_test_suite=$1
  local IFS=$' \t\n'

  bashunit::internal_log "aggregate_parallel_results" "dir:$temp_dir_parallel_test_suite"

  local total_failed=0
  local total_passed=0
  local total_skipped=0
  local total_incomplete=0
  local total_snapshot=0

  local script_dir=""
  # Include hidden keys without matching . or .., regardless of dotglob state.
  for script_dir in "$temp_dir_parallel_test_suite"/[!.]* \
    "$temp_dir_parallel_test_suite"/.[!.]* "$temp_dir_parallel_test_suite"/..?*; do
    # Skip unmatched patterns so an empty run keeps machine-readable output valid.
    [ -d "$script_dir" ] || continue
    shopt -s nullglob
    # Bash 3.0 compatible: separate declaration and assignment for arrays
    local result_files
    result_files=("$script_dir"/*.result)
    shopt -u nullglob

    if [ ${#result_files[@]} -eq 0 ]; then
      # Newline-terminated: without it this ran into the totals line the
      # summary prints next, so `--parallel` rendered an empty run as
      # "No tests found  Tests:      0 total" where sequential rendered
      # "Tests:      0 total".
      printf "%sNo tests found%s\n" "$_BASHUNIT_COLOR_SKIPPED" "$_BASHUNIT_COLOR_DEFAULT"
      continue
    fi

    local result_file=""
    for result_file in "${result_files[@]+"${result_files[@]}"}"; do
      local result_line="" line=""
      while IFS= builtin read -r line || [ -n "$line" ]; do
        [ -z "$line" ] || result_line=$line
      done <"$result_file"

      if ! bashunit::state::decode_counts "$result_line"; then
        bashunit::internal_log "aggregate_parallel_results" "unparseable result file:$result_file"
      fi
      local failed=$_BASHUNIT_STATE_COUNTS_FAILED_OUT passed=$_BASHUNIT_STATE_COUNTS_PASSED_OUT
      local skipped=$_BASHUNIT_STATE_COUNTS_SKIPPED_OUT incomplete=$_BASHUNIT_STATE_COUNTS_INCOMPLETE_OUT
      local snapshot=$_BASHUNIT_STATE_COUNTS_SNAPSHOT_OUT exit_code=$_BASHUNIT_STATE_COUNTS_EXIT_CODE_OUT

      # Not one of the common fields: only the runner adds it, after a retry.
      local retries=0
      case "$result_line" in
      *"##TEST_RETRIES="*)
        retries="${result_line##*##TEST_RETRIES=}"
        retries="${retries%%##*}"
        case "$retries" in '' | *[!0-9]*) retries=0 ;; esac
        ;;
      esac

      # Add to the total counts
      total_failed=$((total_failed + failed))
      total_passed=$((total_passed + passed))
      total_skipped=$((total_skipped + skipped))
      total_incomplete=$((total_incomplete + incomplete))
      total_snapshot=$((total_snapshot + snapshot))

      # A test can go on after an error that the shell reports, and end with 0.
      case "$result_line" in *"##TEST_RUNTIME_ERROR=1##"*) exit_code=1 ;; esac

      if [ "${failed:-0}" -gt 0 ] || [ "${exit_code:-0}" -ne 0 ]; then
        bashunit::state::add_tests_failed
        continue
      fi

      if [ "${snapshot:-0}" -gt 0 ]; then
        bashunit::state::add_tests_snapshot
        continue
      fi

      if [ "${incomplete:-0}" -gt 0 ]; then
        bashunit::state::add_tests_incomplete
        continue
      fi

      if [ "${skipped:-0}" -gt 0 ]; then
        bashunit::state::add_tests_skipped
        continue
      fi

      # Check for risky test (zero assertions, no error)
      local total_for_test=$((failed + passed + skipped + incomplete + snapshot))
      if [ "$total_for_test" -eq 0 ]; then
        if bashunit::env::is_fail_on_risky_enabled; then
          bashunit::state::add_tests_failed
        else
          bashunit::state::add_tests_risky
        fi
        continue
      fi

      if [ "$retries" -gt 0 ]; then
        bashunit::state::add_tests_flaky
      fi
      bashunit::state::add_tests_passed
    done
  done

  export _BASHUNIT_ASSERTIONS_FAILED=$total_failed
  export _BASHUNIT_ASSERTIONS_PASSED=$total_passed
  export _BASHUNIT_ASSERTIONS_SKIPPED=$total_skipped
  export _BASHUNIT_ASSERTIONS_INCOMPLETE=$total_incomplete
  export _BASHUNIT_ASSERTIONS_SNAPSHOT=$total_snapshot

  bashunit::internal_log "aggregate_totals" \
    "failed:$total_failed" \
    "passed:$total_passed" \
    "skipped:$total_skipped" \
    "incomplete:$total_incomplete" \
    "snapshot:$total_snapshot"
}

