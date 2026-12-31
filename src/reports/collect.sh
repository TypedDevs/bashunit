#!/usr/bin/env bash

# Collected per-test results: the shared arrays every report writer reads, and the API the runner calls to fill them.

# Strips ANSI CSI escape sequences (color codes, cursor moves, erase-line, ...)
# from $1. Shared by every writer's own escape/encode function below as their
# first step, so the definition of "what is an ANSI escape sequence" for
# report output lives in exactly one place instead of one regex per format.
function bashunit::reports::__strip_ansi() {
  printf '%s' "$1" | bashunit::str::edit_bytes $'s/\x1b\\[[0-9;]*[a-zA-Z]//g'
}

_BASHUNIT_REPORTS_TEST_FAILURE_LINES=()
_BASHUNIT_REPORTS_TEST_FUNCTIONS=()
_BASHUNIT_REPORTS_TEST_FILES=()
_BASHUNIT_REPORTS_TEST_NAMES=()
_BASHUNIT_REPORTS_TEST_STATUSES=()
_BASHUNIT_REPORTS_TEST_DURATIONS=()
_BASHUNIT_REPORTS_TEST_ASSERTIONS=()
_BASHUNIT_REPORTS_TEST_FAILURES=()
_BASHUNIT_REPORTS_TEST_LINES=()
_BASHUNIT_REPORTS_TEST_RETRIES=()
_BASHUNIT_REPORTS_TEST_OUTPUTS=()
# Where the values of a failed comparison are, see leave_compared_values.
_BASHUNIT_REPORTS_TEST_COMPARED=()

# The captured output of the test about to be recorded. The runner sets this
# once per test before the add_test_* dispatch, so the report writers can carry
# it (JUnit <system-out>) without threading one more argument through every
# wrapper; add_test consumes and clears it.
_BASHUNIT_REPORTS_CURRENT_OUTPUT=""
_BASHUNIT_REPORTS_FILE_ORDINAL=0
_BASHUNIT_REPORTS_CONTROL_RECORD_ORDINAL=0
_BASHUNIT_REPORTS_WORKER_RECORD_ORDINAL=0
_BASHUNIT_REPORTS_RECORD_SCOPE=control

# Arguments: $1 - what the test printed, $2 - the results in it, which the reports have apart
function bashunit::reports::set_current_test_output() {
  _BASHUNIT_REPORTS_CURRENT_OUTPUT="$1"
  if [ -n "${2-}" ] && bashunit::reports::is_enabled; then
    _BASHUNIT_REPORTS_CURRENT_OUTPUT="$(bashunit::runner::extract_assertion_runtime_output "$1" "$2")"
  fi
}

function bashunit::reports::add_test_snapshot() {
  bashunit::reports::add_test "$1" "$2" "$3" "$4" "snapshot"
}

function bashunit::reports::add_test_incomplete() {
  bashunit::reports::add_test "$1" "$2" "$3" "$4" "incomplete" "${5-}"
}

function bashunit::reports::add_test_skipped() {
  bashunit::reports::add_test "$1" "$2" "$3" "$4" "skipped" "${5-}"
}

function bashunit::reports::add_test_passed() {
  bashunit::reports::add_test "$1" "$2" "$3" "$4" "passed"
}

function bashunit::reports::add_test_risky() {
  bashunit::reports::add_test "$1" "$2" "$3" "$4" "risky"
}

function bashunit::reports::add_test_failed() {
  bashunit::reports::add_test "$1" "$2" "$3" "$4" "failed" "$5"
}

##
# A test that passed, but not on the first attempt. Carries the retry count and
# the first attempt's failure message, which is the whole diagnostic value and
# is otherwise discarded when the retry loop overwrites the losing attempt.
# Arguments: $1 file, $2 name, $3 duration, $4 assertions, $5 first failure,
# $6 retries.
##
function bashunit::reports::add_test_flaky() {
  bashunit::reports::add_test "$1" "$2" "$3" "$4" "flaky" "$5" "$6"
}

# Returns 0 when any report output is requested.
function bashunit::reports::is_enabled() {
  [ -n "${BASHUNIT_REPORT_TAP:-}" ] ||
    bashunit::env::is_tap_output_enabled ||
    bashunit::reports::needs_durations
}

function bashunit::reports::has_json() {
  [ -n "${BASHUNIT_REPORT_JSON:-}" ] || bashunit::env::is_json_output_enabled
}

# Returns 0 when a report is requested that says how long a test took: any but TAP.
function bashunit::reports::needs_durations() {
  [ -n "${BASHUNIT_LOG_JUNIT:-}" ] ||
    [ -n "${BASHUNIT_REPORT_HTML:-}" ] ||
    [ -n "${BASHUNIT_LOG_GHA:-}" ] ||
    bashunit::reports::has_json ||
    [ -n "${BASHUNIT_REPORT_MD:-}" ] ||
    bashunit::env::is_junit_output_enabled ||
    bashunit::env::should_append_step_summary ||
    bashunit::env::should_print_gha_annotations
}

function bashunit::reports::add_test() {
  # Skip tracking when no report output is requested
  bashunit::reports::is_enabled || return 0

  local file="$1"
  bashunit::reports::valid_text_to_slot "$2"
  local test_name=$_BASHUNIT_REPORTS_VALID_TEXT_OUT
  local duration="$3"
  local assertions="$4"
  local status="$5"
  bashunit::reports::valid_text_to_slot "${6:-}"
  local failure_message=$_BASHUNIT_REPORTS_VALID_TEXT_OUT
  local retries="${7:-0}"
  local failure_line="${_BASHUNIT_REPORTS_CURRENT_FAILURE_LINE:-}"
  case "$failure_line" in
  '' | *[!0-9]*) failure_line="" ;;
  esac
  bashunit::reports::valid_text_to_slot "$_BASHUNIT_REPORTS_CURRENT_OUTPUT"
  local test_output=$_BASHUNIT_REPORTS_VALID_TEXT_OUT
  _BASHUNIT_REPORTS_CURRENT_OUTPUT=""

  # Resolve file:line only for enabled reports, and require the current file so
  # stale locations from an earlier test cannot mislabel the row.
  bashunit::runner::ensure_test_location
  local line=""
  case "${_BASHUNIT_TEST_LOCATION:-}" in
    "$file":*) line="${_BASHUNIT_TEST_LOCATION##*:}" ;;
  esac

  local compared=${_BASHUNIT_REPORTS_CURRENT_COMPARED:-}
  if [ -n "$compared" ] && [ ! -f "$compared.expected" ]; then
    compared=""
  fi

  # Sidecars avoid Bash 3's bytewise read on large diagnostics.
  if bashunit::parallel::is_enabled; then
    local file_order="00000000$_BASHUNIT_REPORTS_FILE_ORDINAL"
    file_order="${file_order: -8}"
    local row_order="00000000$_BASHUNIT_RUNNER_RESULT_ORDINAL"
    row_order="${row_order: -8}"
    local record_kind=0
    local record_order=00000000
    if [ "$_BASHUNIT_REPORTS_RECORD_SCOPE" = worker ]; then
      _BASHUNIT_REPORTS_WORKER_RECORD_ORDINAL=$((_BASHUNIT_REPORTS_WORKER_RECORD_ORDINAL + 1))
      record_order="00000000$_BASHUNIT_REPORTS_WORKER_RECORD_ORDINAL"
      record_order="${record_order: -8}"
    else
      record_kind=1
      _BASHUNIT_REPORTS_CONTROL_RECORD_ORDINAL=$((_BASHUNIT_REPORTS_CONTROL_RECORD_ORDINAL + 1))
      record_order="00000000$_BASHUNIT_REPORTS_CONTROL_RECORD_ORDINAL"
      record_order="${record_order: -8}"
    fi
    local record_token="$file_order$row_order$record_kind$record_order"
    local record="$REPORTS_OUTPUT_PATH.$record_token.record"
    local has_failure=0
    local has_output=0
    local write_failed=false
    if [ -n "$failure_message" ]; then
      has_failure=1
      printf '%s_' "$failure_message" >"$record.failure" 2>/dev/null || write_failed=true
    fi
    if [ -n "$test_output" ]; then
      has_output=1
      printf '%s_' "$test_output" >"$record.output" 2>/dev/null || write_failed=true
    fi
    if [ "$write_failed" = false ]; then
      printf '%s\0' "$file" "$test_name" "$status" "$duration" "$assertions" "$line" "$retries" \
        "$has_failure" "$has_output" "${_BASHUNIT_REPORTS_CURRENT_FUNCTION:-}" "$failure_line" "$compared" \
        >"$record" 2>/dev/null || write_failed=true
    fi
    if [ "$write_failed" = false ]; then
      # A 26-byte builtin append publishes the complete row.
      # With echo, because the printf of Bash 3.0 returns 0 when it could not write.
      builtin echo "$record_token" >>"$REPORTS_OUTPUT_PATH" 2>/dev/null || write_failed=true
    fi
    if [ "$write_failed" = true ]; then
      printf 'bashunit: unable to write report record %s\n' "$record" >&2
    fi
  fi

  _BASHUNIT_REPORTS_TEST_COMPARED[${#_BASHUNIT_REPORTS_TEST_FILES[@]}]=$compared
  _BASHUNIT_REPORTS_TEST_FAILURE_LINES[${#_BASHUNIT_REPORTS_TEST_FILES[@]}]="$failure_line"
  _BASHUNIT_REPORTS_TEST_FUNCTIONS[${#_BASHUNIT_REPORTS_TEST_FILES[@]}]="${_BASHUNIT_REPORTS_CURRENT_FUNCTION:-}"
  _BASHUNIT_REPORTS_TEST_FILES[${#_BASHUNIT_REPORTS_TEST_FILES[@]}]="$file"
  _BASHUNIT_REPORTS_TEST_NAMES[${#_BASHUNIT_REPORTS_TEST_NAMES[@]}]="$test_name"
  _BASHUNIT_REPORTS_TEST_STATUSES[${#_BASHUNIT_REPORTS_TEST_STATUSES[@]}]="$status"
  _BASHUNIT_REPORTS_TEST_ASSERTIONS[${#_BASHUNIT_REPORTS_TEST_ASSERTIONS[@]}]="$assertions"
  _BASHUNIT_REPORTS_TEST_DURATIONS[${#_BASHUNIT_REPORTS_TEST_DURATIONS[@]}]="$duration"
  _BASHUNIT_REPORTS_TEST_FAILURES[${#_BASHUNIT_REPORTS_TEST_FAILURES[@]}]="$failure_message"
  _BASHUNIT_REPORTS_TEST_LINES[${#_BASHUNIT_REPORTS_TEST_LINES[@]}]="$line"
  _BASHUNIT_REPORTS_TEST_RETRIES[${#_BASHUNIT_REPORTS_TEST_RETRIES[@]}]="$retries"
  _BASHUNIT_REPORTS_TEST_OUTPUTS[${#_BASHUNIT_REPORTS_TEST_OUTPUTS[@]}]="$test_output"

  if bashunit::env::is_tap_stream_enabled; then
    bashunit::reports::print_tap_result $((${#_BASHUNIT_REPORTS_TEST_NAMES[@]} - 1))
  fi
}

_BASHUNIT_REPORTS_INCOMPLETE=false

# Notes whether a report that the user asked for has fewer tests than the run. The rows of a
# parallel run are in its scratch folder, which a test can delete.
# Returns 1 when it has fewer
function bashunit::reports::check_complete() {
  bashunit::parallel::is_enabled || return 0
  local requested="${BASHUNIT_REPORT_TAP:-}${BASHUNIT_LOG_JUNIT:-}${BASHUNIT_REPORT_HTML:-}"
  requested="$requested${BASHUNIT_LOG_GHA:-}${BASHUNIT_REPORT_JSON:-}${BASHUNIT_REPORT_MD:-}"
  [ -n "$requested" ] || bashunit::env::is_machine_output_enabled || return 0

  local total=$((_BASHUNIT_TESTS_PASSED + _BASHUNIT_TESTS_FAILED + _BASHUNIT_TESTS_SKIPPED))
  total=$((total + _BASHUNIT_TESTS_INCOMPLETE + _BASHUNIT_TESTS_SNAPSHOT + _BASHUNIT_TESTS_RISKY))
  [ "${#_BASHUNIT_REPORTS_TEST_NAMES[@]}" -lt "$total" ] || return 0

  _BASHUNIT_REPORTS_INCOMPLETE=true
  printf "Error: the reports do not have all tests: %s of %s got lost. %s\n" \
    "$((total - ${#_BASHUNIT_REPORTS_TEST_NAMES[@]}))" "$total" \
    "A test may have deleted the temporary files of the run." >&2
  return 1
}

_BASHUNIT_REPORTS_SPOOLED_FIELD_OUT=""

# Reads the failure or the output of a spooled row into the slot. Each ends with a mark, so
# line ends stay, and a text that was not written to its end is noticed.
# Arguments: $1 - the file
function bashunit::reports::__spooled_field_to_slot() {
  if [ ! -f "$1" ]; then
    printf 'bashunit: missing report field %s\n' "$1" >&2
    return 1
  fi
  _BASHUNIT_REPORTS_SPOOLED_FIELD_OUT=$(<"$1")
  case "$_BASHUNIT_REPORTS_SPOOLED_FIELD_OUT" in
  *_) _BASHUNIT_REPORTS_SPOOLED_FIELD_OUT=${_BASHUNIT_REPORTS_SPOOLED_FIELD_OUT%?} ;;
  *) printf 'bashunit: incomplete report field %s\n' "$1" >&2 && return 1 ;;
  esac
}

##
# Replays rows spooled by parallel workers into the report arrays, in the order of a
# sequential run. Called once in the parent before any report is generated;
# a no-op sequentially, where add_test filled the arrays directly.
##
function bashunit::reports::load_spooled() {
  bashunit::reports::is_enabled || return 0
  bashunit::parallel::is_enabled || return 0
  [ -f "$REPORTS_OUTPUT_PATH" ] || return 0

  # The spool is the complete record of a parallel run, so it replaces the
  # arrays rather than appending to them.
  #
  # A worker's own arrays die with it, so for a worker's row appending would be
  # right. But a file-level hook failure is recorded by the PARENT -- see
  # runner/hooks.sh record_file_hook_failure -- and add_test fills the arrays
  # for every caller while spooling only under --parallel. That row was
  # therefore in both places, and replaying it appended a second copy: a failing
  # set_up_before_script was reported as two failed tests where the console
  # summary of the same run said one.
  _BASHUNIT_REPORTS_TEST_FAILURE_LINES=()
  _BASHUNIT_REPORTS_TEST_FUNCTIONS=()
  _BASHUNIT_REPORTS_TEST_FILES=()
  _BASHUNIT_REPORTS_TEST_NAMES=()
  _BASHUNIT_REPORTS_TEST_STATUSES=()
  _BASHUNIT_REPORTS_TEST_DURATIONS=()
  _BASHUNIT_REPORTS_TEST_ASSERTIONS=()
  _BASHUNIT_REPORTS_TEST_FAILURES=()
  _BASHUNIT_REPORTS_TEST_LINES=()
  _BASHUNIT_REPORTS_TEST_RETRIES=()
  _BASHUNIT_REPORTS_TEST_OUTPUTS=() _BASHUNIT_REPORTS_TEST_COMPARED=()

  # Without `sort`, such as after a hook that changes PATH, only the order is another one.
  bashunit::dependencies::run sort -o "$REPORTS_OUTPUT_PATH" "$REPORTS_OUTPUT_PATH" 2>/dev/null || true

  local record_token record file test_name status duration assertions failure_message line retries test_output
  local has_failure has_output test_function failure_line compared
  while IFS= read -r record_token; do
    case "$record_token" in
      *[!0-9]* | "")
        printf 'bashunit: invalid report record token %s\n' "$record_token" >&2
        continue
        ;;
    esac
    if [ "${#record_token}" -ne 25 ]; then
      printf 'bashunit: invalid report record token %s\n' "$record_token" >&2
      continue
    fi
    record="$REPORTS_OUTPUT_PATH.$record_token.record"
    if [ ! -f "$record" ]; then
      printf 'bashunit: missing report record %s\n' "$record" >&2
      continue
    fi
    if {
      IFS= read -r -d '' file &&
        IFS= read -r -d '' test_name &&
        IFS= read -r -d '' status &&
        IFS= read -r -d '' duration &&
        IFS= read -r -d '' assertions &&
        IFS= read -r -d '' line &&
        IFS= read -r -d '' retries &&
        IFS= read -r -d '' has_failure &&
        IFS= read -r -d '' has_output &&
        IFS= read -r -d '' test_function &&
        IFS= read -r -d '' failure_line &&
        IFS= read -r -d '' compared
    } <"$record"; then
      :
    else
      printf 'bashunit: incomplete report record %s\n' "$record" >&2
      continue
    fi
    failure_message=""
    test_output=""
    if [ "$has_failure" = 1 ]; then
      bashunit::reports::__spooled_field_to_slot "$record.failure" || continue
      failure_message=$_BASHUNIT_REPORTS_SPOOLED_FIELD_OUT
    fi
    if [ "$has_output" = 1 ]; then
      bashunit::reports::__spooled_field_to_slot "$record.output" || continue
      test_output=$_BASHUNIT_REPORTS_SPOOLED_FIELD_OUT
    fi
    local n=${#_BASHUNIT_REPORTS_TEST_FILES[@]}
    _BASHUNIT_REPORTS_TEST_FAILURE_LINES[n]=$failure_line _BASHUNIT_REPORTS_TEST_COMPARED[n]=$compared
    _BASHUNIT_REPORTS_TEST_FUNCTIONS[n]=$test_function
    _BASHUNIT_REPORTS_TEST_FILES[n]=$file
    _BASHUNIT_REPORTS_TEST_NAMES[n]=$test_name
    _BASHUNIT_REPORTS_TEST_STATUSES[n]=$status
    _BASHUNIT_REPORTS_TEST_DURATIONS[n]=$duration
    _BASHUNIT_REPORTS_TEST_ASSERTIONS[n]=$assertions
    _BASHUNIT_REPORTS_TEST_FAILURES[n]=$failure_message
    _BASHUNIT_REPORTS_TEST_LINES[n]=$line
    _BASHUNIT_REPORTS_TEST_RETRIES[n]=$retries
    _BASHUNIT_REPORTS_TEST_OUTPUTS[n]=$test_output
  done <"$REPORTS_OUTPUT_PATH"
}
