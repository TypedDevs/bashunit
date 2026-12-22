#!/usr/bin/env bash

# Hot-path result helpers below return their value via a dedicated global slot
# (`_BASHUNIT_RUNNER_*_OUT`) instead of stdout. This avoids the per-test
# `$(...)` subshell capture that dominated the result-parsing hot path. Callers
# invoke the helper and immediately read the slot:
#
#   bashunit::runner::extract_subshell_type "$subshell_output"
#   type=$_BASHUNIT_RUNNER_TYPE_OUT
#
# A dedicated slot per helper (rather than one shared slot) means nested or
# adjacent calls cannot clobber each other and callers don't need to copy out
# before every other helper runs.
_BASHUNIT_RUNNER_FIELD_OUT=""
_BASHUNIT_RUNNER_TOTAL_OUT=""
_BASHUNIT_RUNNER_TYPE_OUT=""
_BASHUNIT_RUNNER_COUNTS_LINE_OUT=""
_BASHUNIT_RUNNER_SUBSHELL_OUTPUT_OUT=""
# Per-suite ordinal for naming a parallel worker's `.result` file. Set by
# call_test_functions (single-threaded dispatch) just before each backgrounded
# run_test; the fork inherits the value, so every test in a file gets a unique,
# collision-free name in its per-suite dir without forking mktemp/mv.
_BASHUNIT_RUNNER_RESULT_ORDINAL=0
# Suffix appended to a passed-test line when it only passed after retrying.
_BASHUNIT_RETRY_NOTE=""

# Writes the value of an encoded field (##KEY=value##) into _BASHUNIT_RUNNER_FIELD_OUT.
# Arguments: $1 test_execution_result, $2 key
function bashunit::runner::extract_encoded_field() {
  local test_execution_result=$1
  local key=$2
  local marker="##${key}="
  case "$test_execution_result" in
  *"$marker"*)
    local rest="${test_execution_result#*"$marker"}"
    _BASHUNIT_RUNNER_FIELD_OUT="${rest%%##*}"
    ;;
  *) _BASHUNIT_RUNNER_FIELD_OUT="" ;;
  esac
}

# Writes the sum of all ASSERTIONS_* counters into _BASHUNIT_RUNNER_TOTAL_OUT.
# Arguments: $1 test_execution_result
function bashunit::runner::compute_total_assertions() {
  bashunit::runner::extract_result_counts "$1"
  local total=$((_BASHUNIT_STATE_COUNTS_FAILED_OUT + _BASHUNIT_STATE_COUNTS_PASSED_OUT))
  total=$((total + _BASHUNIT_STATE_COUNTS_SKIPPED_OUT + _BASHUNIT_STATE_COUNTS_INCOMPLETE_OUT))
  _BASHUNIT_RUNNER_TOTAL_OUT=$((total + _BASHUNIT_STATE_COUNTS_SNAPSHOT_OUT))
}

# Writes the type of the recorded results into _BASHUNIT_RUNNER_TYPE_OUT: the first one that
# is a failure, or else the first one.
# Arguments: $1 subshell_output
function bashunit::runner::extract_subshell_type() {
  local type=$1
  case "$type" in
  $'\x1e[fail'*) ;;
  *$'\x1e[fail'*) type="[fail${type#*$'\x1e[fail'}" ;;
  esac
  type="${type%%]*}"
  _BASHUNIT_RUNNER_TYPE_OUT="${type#*[}"
}

_BASHUNIT_RUNNER_TEXT_OUT=""

# Writes the text of an encoded field into the slot. The empty case (a passing test
# with no captured output) needs no process.
# Arguments: $1 - base64, or "@" and the name of a file of the run
function bashunit::runner::decode_text_to_slot() {
  case "$1" in
  '' | "$_BASHUNIT_BASE64_EMPTY_SENTINEL") _BASHUNIT_RUNNER_TEXT_OUT="" ;;
  @*) _BASHUNIT_RUNNER_TEXT_OUT="$("$CAT" "$_BASHUNIT_RUN_OUTPUT_DIR/${1#@}" 2>/dev/null)" ;;
  *) _BASHUNIT_RUNNER_TEXT_OUT="$(bashunit::helper::decode_base64 "$1")" ;;
  esac
}

# Writes why a test was skipped or is incomplete into _BASHUNIT_RUNNER_TEXT_OUT.
# Arguments: $1 test_execution_result
function bashunit::runner::reason_to_slot() {
  bashunit::runner::extract_encoded_field "$1" TEST_REASON
  bashunit::runner::decode_text_to_slot "$_BASHUNIT_RUNNER_FIELD_OUT"
}

# Writes the decoded subshell output into _BASHUNIT_RUNNER_SUBSHELL_OUTPUT_OUT.
# Arguments: $1 test_execution_result
function bashunit::runner::decode_subshell_output() {
  local test_execution_result="$1"

  local encoded_output="${test_execution_result##*##TEST_OUTPUT=}"
  bashunit::runner::decode_text_to_slot "${encoded_output%%##*}"
  _BASHUNIT_RUNNER_SUBSHELL_OUTPUT_OUT=$_BASHUNIT_RUNNER_TEXT_OUT
}

# Whether a line only holds the characters that --simple prints for tests.
function bashunit::runner::is_simple_progress_output() {
  local output="$1"

  local color
  case "$output" in
  '') return 1 ;;
  *$'\033'*)
    for color in \
      "$_BASHUNIT_COLOR_DEFAULT" \
      "$_BASHUNIT_COLOR_PASSED" \
      "$_BASHUNIT_COLOR_FAILED" \
      "$_BASHUNIT_COLOR_SKIPPED" \
      "$_BASHUNIT_COLOR_INCOMPLETE" \
      "$_BASHUNIT_COLOR_SNAPSHOT" \
      "$_BASHUNIT_COLOR_RISKY"; do
      [ -n "$color" ] && output="${output//"$color"/}"
    done
    ;;
  esac

  case "$output" in
  *[!.FSINRE?]*) return 1 ;;
  esac
  return 0
}

# Prints the output of a test without the assertion failures in it and without
# blank lines at the end. Each line of a failure stands for one line of the output,
# so an equal line that the test printed itself stays.
# Arguments: $1 - the output, $2 - the failures as the console shows them, or the
#            message of a hook that failed
function bashunit::runner::extract_assertion_runtime_output() {
  local line failures next=0 last=0
  failures=()
  while IFS= read -r line; do
    failures[last]=${line#"${line%%[![:space:]]*}"}
    last=$((last + 1))
  done <<EOF
$2
EOF

  local lines count=0
  lines=()
  while IFS= read -r line; do
    if [ "$next" -lt "$last" ]; then
      # Without the indentation, because TAP uses another one.
      if [ "${line#"${line%%[![:space:]]*}"}" = "${failures[next]}" ]; then
        next=$((next + 1))
        continue
      fi
      # The test did not end its line before the assertion failed.
      case "${failures[next]}" in
      *"✗"*)
        case "$line" in
        *"${failures[next]}")
          line=${line%"${failures[next]}"}
          next=$((next + 1))
          ;;
        esac
        ;;
      esac
    fi
    if bashunit::runner::is_simple_progress_output "$line"; then
      continue
    fi
    lines[count]=$line
    count=$((count + 1))
  done <<EOF
$1
EOF

  # Joined once: appending the lines one by one is slow on Bash 3. The caller
  # captures this, which drops the blank lines at the end.
  local IFS=$'\n'
  printf '%s\n' "${lines[*]-}"
}

# Reads the counters of a result, which is the last line of an output, into the
# _BASHUNIT_STATE_COUNTS_*_OUT slots, and the line itself into its own one. The retry loop
# judges an attempt with it, so it adds them to no total.
# Arguments: $1 - the output
function bashunit::runner::extract_result_counts() {
  _BASHUNIT_RUNNER_COUNTS_LINE_OUT=$1
  # Stripping a missing newline is slow on Bash 3 when a test prints one long line.
  case "$1" in
  *$'\n'*) _BASHUNIT_RUNNER_COUNTS_LINE_OUT=${1##*$'\n'} ;;
  esac
  bashunit::state::decode_counts "$_BASHUNIT_RUNNER_COUNTS_LINE_OUT" || true
}
