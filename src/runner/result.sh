#!/usr/bin/env bash

function bashunit::runner::parse_result() {
  local fn_name=$1
  shift
  local execution_result=$1
  shift
  local IFS=$' \t\n'
  local -a args
  args=("$@")

  if bashunit::parallel::is_enabled; then
    bashunit::runner::parse_result_parallel "$fn_name" "$execution_result" ${args+"${args[@]}"}
  else
    bashunit::runner::parse_result_sync "$fn_name" "$execution_result"
  fi
}

_BASHUNIT_RUNNER_SUITE_DIR_OUT=""

# The parent assigns a file ordinal before forking, keeping scratch names short and unique.
function bashunit::runner::parallel_suite_dir_to_slot() {
  _BASHUNIT_RUNNER_SUITE_DIR_OUT="${TEMP_DIR_PARALLEL_TEST_SUITE}/${_BASHUNIT_RUNNER_FILE_SLOT}"
}

_BASHUNIT_RUNNER_FILE_SLOT=0

function bashunit::runner::parse_result_parallel() {
  local fn_name=$1
  shift
  local execution_result=$1
  bashunit::runner::parallel_suite_dir_to_slot
  local test_suite_dir=$_BASHUNIT_RUNNER_SUITE_DIR_OUT
  [ -d "$test_suite_dir" ] || mkdir -p "$test_suite_dir"

  local unique_test_result_file="${test_suite_dir}/${_BASHUNIT_RUNNER_RESULT_ORDINAL}.result"

  bashunit::internal_log "[PARA]" "fn_name:$fn_name" "execution_result:$execution_result"

  bashunit::runner::parse_result_sync "$fn_name" "$execution_result"

  # Reports retain the output separately. The parent only sums the counters and retries.
  local result_line=$_BASHUNIT_RUNNER_COUNTS_LINE_OUT
  case "$result_line" in
  *'##ASSERTIONS_FAILED='*'##TEST_HOOK_FAILURE='*'##TEST_RETRIES='*)
    local fields=${result_line##*##ASSERTIONS_FAILED=}
    result_line="##ASSERTIONS_FAILED=${fields%%##TEST_HOOK_FAILURE=*}##TEST_RETRIES=${fields##*##TEST_RETRIES=}"
    ;;
  esac
  printf '%s\n' "$result_line" >"$unique_test_result_file"
}

# Publish parallel file-hook failures through a dedicated .result record,
# since counters in the worker subshell cannot reach the parent summary.
# Use a fixed basename outside per-test ordinals, and write only on failure
# so zero assertions with exit 0 cannot add a phantom risky test.
# Arguments are status, file and an optional result basename.
function bashunit::runner::publish_file_hook_failure() {
  local status=$1
  local test_file=$2
  # Named per source of failure, so a file that both aborts on an annotation and
  # fails its teardown does not have one payload overwrite the other.
  local slot=${3:-tear_down_after_script}

  [ "$status" -ne 0 ] || return 0
  bashunit::parallel::is_enabled || return 0

  bashunit::runner::parallel_suite_dir_to_slot
  local test_suite_dir=$_BASHUNIT_RUNNER_SUITE_DIR_OUT
  [ -d "$test_suite_dir" ] || mkdir -p "$test_suite_dir"

  # Hand-built rather than exported: export_subshell_context would carry the
  # assertion totals this file's own tests already published, and the aggregator
  # would count every one of them twice. The hook contributes a failed test, no
  # assertions.
  local payload="\
##ASSERTIONS_FAILED=0\
##ASSERTIONS_PASSED=0\
##ASSERTIONS_SKIPPED=0\
##ASSERTIONS_INCOMPLETE=0\
##ASSERTIONS_SNAPSHOT=0\
##TEST_EXIT_CODE=$status##"
  printf '%s\n' "$payload" >"$test_suite_dir/$slot.result"
}

# Record an annotation rejection through both report rows and result payloads.
# Both writes belong to the rejecting worker, which knows the failing function
# and reason. Writing again in the parent would double-count the failure.
# Stderr already carries the diagnostic, so do not print another console line.
# Arguments are test file and selected function names.
function bashunit::runner::report_annotation_abort() {
  local test_file=$1
  local _BASHUNIT_REPORTS_CURRENT_FUNCTION=""
  case " $2 " in
  *" $_BASHUNIT_ANNOT_REJECT_FN_OUT "*) _BASHUNIT_REPORTS_CURRENT_FUNCTION=$_BASHUNIT_ANNOT_REJECT_FN_OUT ;;
  esac

  local normalized_fn
  normalized_fn="$(bashunit::helper::normalize_test_function_name \
    "$_BASHUNIT_ANNOT_REJECT_FN_OUT")"
  bashunit::reports::add_test_failed \
    "$test_file" "$normalized_fn" 0 0 "$_BASHUNIT_ANNOT_REJECT_MSG_OUT"
  bashunit::runner::publish_file_hook_failure 1 "$test_file" "annotation_abort"
}

function bashunit::runner::parse_result_sync() {
  local fn_name=$1
  local execution_result=$2

  bashunit::runner::extract_result_counts "$execution_result"

  bashunit::internal_log "[SYNC]" "fn_name:$fn_name" "execution_result:$execution_result"

  _BASHUNIT_ASSERTIONS_PASSED=$((_BASHUNIT_ASSERTIONS_PASSED + _BASHUNIT_RUNNER_COUNTS_PASSED_OUT))
  _BASHUNIT_ASSERTIONS_FAILED=$((_BASHUNIT_ASSERTIONS_FAILED + _BASHUNIT_RUNNER_COUNTS_FAILED_OUT))
  _BASHUNIT_ASSERTIONS_SKIPPED=$((_BASHUNIT_ASSERTIONS_SKIPPED + _BASHUNIT_RUNNER_COUNTS_SKIPPED_OUT))
  _BASHUNIT_ASSERTIONS_INCOMPLETE=$((_BASHUNIT_ASSERTIONS_INCOMPLETE + _BASHUNIT_RUNNER_COUNTS_INCOMPLETE_OUT))
  _BASHUNIT_ASSERTIONS_SNAPSHOT=$((_BASHUNIT_ASSERTIONS_SNAPSHOT + _BASHUNIT_RUNNER_COUNTS_SNAPSHOT_OUT))
  _BASHUNIT_TEST_EXIT_CODE=$((_BASHUNIT_TEST_EXIT_CODE + _BASHUNIT_RUNNER_COUNTS_EXIT_CODE_OUT))

  bashunit::internal_log "result_summary" \
    "failed:$_BASHUNIT_RUNNER_COUNTS_FAILED_OUT" \
    "passed:$_BASHUNIT_RUNNER_COUNTS_PASSED_OUT" \
    "skipped:$_BASHUNIT_RUNNER_COUNTS_SKIPPED_OUT" \
    "incomplete:$_BASHUNIT_RUNNER_COUNTS_INCOMPLETE_OUT" \
    "snapshot:$_BASHUNIT_RUNNER_COUNTS_SNAPSHOT_OUT" \
    "exit_code:$_BASHUNIT_RUNNER_COUNTS_EXIT_CODE_OUT"
}

# Arguments: $1 - test file, $2 - function, or empty for the file, $3 - message, $4 - output,
#            $5 - function to rerun, $6 - for an error, "<file>:<line>" of its cause
#            or "unknown", $7 - failed assertions of a test with an error
function bashunit::runner::write_failure_result_output() {
  local test_file=$1
  local fn_name=$2
  local error_msg=$3
  local raw_output="${4:-}"
  local rerun_function=${5-$fn_name}
  local error_location=${6:-}
  local failed_assertions=${7:-}

  local line_number=""
  if [ -n "$fn_name" ]; then
    line_number=$(bashunit::helper::get_function_line_number "$fn_name" "$test_file")
  elif [ "${error_location%:*}" = "$test_file" ]; then
    line_number=${error_location##*:}
  fi

  local test_nr="*"
  if ! bashunit::parallel::is_enabled; then
    test_nr=$(bashunit::state::get_tests_failed)
  fi

  local output_section=""
  if [ -n "$raw_output" ] && bashunit::env::is_show_output_on_failure_enabled; then
    bashunit::console_results::indent_output_to_slot "$raw_output"
    output_section=$'\n'"$_BASHUNIT_CONSOLE_INDENTED_OUT"
  fi

  local source_context=""
  if [ -n "$error_location" ]; then
    source_context=$(bashunit::runner::get_error_source_context "$error_location")
  elif [ -n "$line_number" ] && [ -f "$test_file" ]; then
    source_context=$(bashunit::runner::get_failure_source_context \
      "$test_file" "$line_number")
  fi

  local failure_block="$test_nr) $test_file${line_number:+:$line_number}"$'\n'"$error_msg"
  failure_block="$failure_block$output_section$source_context"
  [ -z "$failed_assertions" ] || failure_block="$failure_block"$'\n'"$failed_assertions"
  if [ -n "$rerun_function" ]; then
    bashunit::helper::test_id_to_slot "$test_file" "$rerun_function"
    printf '%s\n    Rerun: %q test --id %q\n' "$failure_block" "$0" "$_BASHUNIT_HELPER_TEST_ID_OUT"
  else
    printf '%s\n' "$failure_block"
  fi >>"$FAILURES_OUTPUT_PATH"
}

_BASHUNIT_RUNNER_SOURCE_LINE_OUT=""

# Writes one line of code without its indentation into the slot, empty when there
# is no such line.
# Arguments: $1 - "<file>:<line>"
function bashunit::runner::source_line_to_slot() {
  local file=${1%:*}
  local wanted=${1##*:}
  _BASHUNIT_RUNNER_SOURCE_LINE_OUT=""
  [ -f "$file" ] || file="${BASHUNIT_WORKING_DIR:-.}/$file"
  case "$wanted" in
  '' | *[!0-9]*) return 0 ;;
  esac
  [ -f "$file" ] || return 0

  local line_text line_num=0
  while IFS= read -r line_text || [ -n "$line_text" ]; do
    line_num=$((line_num + 1))
    if [ "$line_num" -eq "$wanted" ]; then
      _BASHUNIT_RUNNER_SOURCE_LINE_OUT="${line_text#"${line_text%%[![:space:]]*}"}"
      return 0
    fi
  done <"$file"
}

# Prints the line of code that an error names.
# Arguments: $1 - "<file>:<line>"
function bashunit::runner::get_error_source_context() {
  bashunit::runner::source_line_to_slot "$1"
  [ -n "$_BASHUNIT_RUNNER_SOURCE_LINE_OUT" ] || return 0
  printf '\n    %sSource:%s\n    %s%s:%s %s\n' "$_BASHUNIT_COLOR_FAINT" "$_BASHUNIT_COLOR_DEFAULT" \
    "$_BASHUNIT_COLOR_FAINT" "${1##*:}" "$_BASHUNIT_COLOR_DEFAULT" "$_BASHUNIT_RUNNER_SOURCE_LINE_OUT"
}

function bashunit::runner::get_failure_source_context() {
  local file=$1
  local fn_line=$2

  # One builtin read loop keeps process cost independent of function length.
  local line_text line_num=0 assert_lines="" stripped trimmed body
  while IFS= read -r line_text || [ -n "$line_text" ]; do
    line_num=$((line_num + 1))
    # Skip everything before the function definition line.
    if [ "$line_num" -lt "$fn_line" ]; then
      continue
    fi
    # A one-line test closes on its own definition line, so the body lives
    # there: take its assertion and stop before reaching the next function.
    if [ "$line_num" -eq "$fn_line" ]; then
      stripped="${line_text%"${line_text##*[![:space:]]}"}"
      body="${stripped%\}}"
      body="${body%"${body##*[![:space:]]}"}"
      case "$stripped" in
      *"}")
        # A closing `}` follows `;` or `&`; one ending `${var}` leaves the body open.
        case "$body" in
        *";" | *"&") ;;
        *) continue ;;
        esac
        case "$line_text" in
        *assert_* | *assert\ *)
          trimmed="${body#*\{}"
          trimmed="${trimmed%;}"
          trimmed="${trimmed%"${trimmed##*[![:space:]]}"}"
          trimmed="${trimmed#"${trimmed%%[![:space:]]*}"}"
          assert_lines=$'\n'"    ${_BASHUNIT_COLOR_FAINT}${line_num}:${_BASHUNIT_COLOR_DEFAULT} ${trimmed}"
          ;;
        esac
        break
        ;;
      *)
        continue
        ;;
      esac
    fi
    # Stop at the closing brace of the function (a line that is only `}`).
    stripped="${line_text#"${line_text%%[![:space:]]*}"}"
    stripped="${stripped%"${stripped##*[![:space:]]}"}"
    if [ "$stripped" = "}" ]; then
      break
    fi
    # Collect lines containing assert calls
    case "$line_text" in
    *assert_* | *assert\ *)
      trimmed="${line_text#"${line_text%%[![:space:]]*}"}"
      assert_lines="$assert_lines"$'\n'"    ${_BASHUNIT_COLOR_FAINT}${line_num}:${_BASHUNIT_COLOR_DEFAULT} ${trimmed}"
      ;;
    esac
  done <"$file"

  if [ -n "$assert_lines" ]; then
    printf '\n    %sSource:%s%s\n' "$_BASHUNIT_COLOR_FAINT" "$_BASHUNIT_COLOR_DEFAULT" "$assert_lines"
  fi
}

function bashunit::runner::write_skipped_result_output() {
  local test_file=$1
  local fn_name=$2
  local output_msg=$3

  local line_number
  line_number=$(bashunit::helper::get_function_line_number "$fn_name" "$test_file")

  local test_nr="*"
  if ! bashunit::parallel::is_enabled; then
    test_nr=$(bashunit::state::get_tests_skipped)
  fi

  printf '%s) %s:%s\n%s\n' "$test_nr" "$test_file" "$line_number" "$output_msg" >>"$SKIPPED_OUTPUT_PATH"
}

function bashunit::runner::write_incomplete_result_output() {
  local test_file=$1
  local fn_name=$2
  local output_msg=$3

  local line_number
  line_number=$(bashunit::helper::get_function_line_number "$fn_name" "$test_file")

  local test_nr="*"
  if ! bashunit::parallel::is_enabled; then
    test_nr=$(bashunit::state::get_tests_incomplete)
  fi

  printf '%s) %s:%s\n%s\n' "$test_nr" "$test_file" "$line_number" "$output_msg" >>"$INCOMPLETE_OUTPUT_PATH"
}

function bashunit::runner::write_risky_result_output() {
  local test_file=$1
  local fn_name=$2

  local line_number
  line_number=$(bashunit::helper::get_function_line_number "$fn_name" "$test_file")

  local test_nr="*"
  if ! bashunit::parallel::is_enabled; then
    test_nr=$(bashunit::state::get_tests_risky)
  fi

  echo -e "$test_nr) $test_file:$line_number\nTest has no assertions (risky)" >>"$RISKY_OUTPUT_PATH"
}
