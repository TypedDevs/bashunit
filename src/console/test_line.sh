#!/usr/bin/env bash

# The per-test result lines: passed, failed, skipped, incomplete, snapshot, risky, error.

function bashunit::console_results::print_successful_test() {
  local test_name=$1
  shift
  local duration=${1:-"0"}
  shift

  # Pure-bash concatenation (the printf only did %s substitution) to avoid a
  # $(...) fork per passing test.
  local line
  if [ -z "$*" ]; then
    line="${_BASHUNIT_COLOR_PASSED}✓ Passed${_BASHUNIT_COLOR_DEFAULT}: ${test_name}"
  else
    local quoted_args=""
    local arg
    for arg in "$@"; do
      if [ -z "$quoted_args" ]; then
        quoted_args="'$arg'"
      else
        quoted_args="$quoted_args, '$arg'"
      fi
    done
    line="${_BASHUNIT_COLOR_PASSED}✓ Passed${_BASHUNIT_COLOR_DEFAULT}: ${test_name} (${quoted_args})"
  fi

  # Retry annotation (e.g. " (retry 1/2)") set by the runner when a test only
  # passed after retrying; empty in the common no-retry path.
  line="${line}${_BASHUNIT_RETRY_NOTE:-}"

  local full_line=$line
  if bashunit::env::is_show_execution_time_enabled; then
    bashunit::console_results::format_duration_to_slot "$duration"
    bashunit::str::rpad_to_slot "$line" "$_BASHUNIT_CONSOLE_DURATION_OUT"
    full_line=$_BASHUNIT_STR_RPAD_OUT
  fi

  bashunit::console_results::print_line "successful" "$full_line"
}


_BASHUNIT_CONSOLE_LOCATION_OUT=""
_BASHUNIT_TEST_FAILURE_LINE=""
# Set by the bashunit::assert_once flush to the footer of the failure it
# reports, which happened earlier than the flush.
_BASHUNIT_CONSOLE_LOCATION_PINNED=""

##
# Writes the failure footer into _BASHUNIT_CONSOLE_LOCATION_OUT: "at" names the
# line in the running test or hook, or in a file that is loading, and "in" the
# helper the assertion sits in. Frames named bashunit::* or assert* count as the
# assertion, so a custom assertion is not reported as a helper. Without any of
# them on the stack, it falls back to the definition line of the test.
##
function bashunit::console_results::test_location_to_slot() {
  if [ -n "$_BASHUNIT_CONSOLE_LOCATION_PINNED" ]; then
    _BASHUNIT_CONSOLE_LOCATION_OUT=$_BASHUNIT_CONSOLE_LOCATION_PINNED
    return 0
  fi
  _BASHUNIT_CONSOLE_LOCATION_OUT=""
  # Without a function, a file is loading.
  local test_fn=${_BASHUNIT_TEST_LOCATION_FN:-source}
  local test_frame=0 hook_frame=0 helper_frame=0 i
  for ((i = 1; i < ${#FUNCNAME[@]}; i++)); do
    case "${FUNCNAME[$i]}" in
    "$test_fn")
      test_frame=$i
      break
      ;;
    bashunit::* | assert* | source) ;;
    *)
      [ "$helper_frame" -ne 0 ] || helper_frame=$i
      case "${FUNCNAME[$i]}" in set_up | tear_down) hook_frame=$i ;; esac
      ;;
    esac
  done
  if [ "$test_frame" -eq 0 ]; then
    test_frame=$hook_frame
    [ "$helper_frame" -ne "$hook_frame" ] || helper_frame=0
  fi

  local faint=$_BASHUNIT_COLOR_FAINT default=$_BASHUNIT_COLOR_DEFAULT
  if [ "$test_frame" -eq 0 ]; then
    bashunit::runner::ensure_test_location
    if [ -n "${_BASHUNIT_TEST_LOCATION:-}" ]; then
      _BASHUNIT_CONSOLE_LOCATION_OUT=$'\n'"    ${faint}at ${_BASHUNIT_TEST_LOCATION}${default}"
    fi
    return 0
  fi

  local test_source=${BASH_SOURCE[$test_frame]}
  local test_file=${_BASHUNIT_TEST_LOCATION_FILE:-$test_source}
  # The test, or its hook, can come from a file that the test file loads.
  if [ "$test_source" = "$test_file" ] || [ "$test_source" -ef "$test_file" ]; then
    _BASHUNIT_TEST_FAILURE_LINE=${_BASHUNIT_TEST_FAILURE_LINE:-${BASH_LINENO[$((test_frame - 1))]}}
  else
    test_file=$test_source
  fi
  _BASHUNIT_CONSOLE_LOCATION_OUT=$'\n'"    ${faint}at ${test_file}:${BASH_LINENO[$((test_frame - 1))]}${default}"

  if [ "$helper_frame" -eq 0 ]; then
    return 0
  fi
  local helper_name=${FUNCNAME[$helper_frame]}
  local helper_file=${BASH_SOURCE[$helper_frame]}
  local helper_line=${BASH_LINENO[$((helper_frame - 1))]}
  if [ "$helper_file" = "$test_source" ]; then
    helper_file=$test_file
  fi
  local helper_footer="    ${faint}in ${helper_name} at ${helper_file}:${helper_line}${default}"
  _BASHUNIT_CONSOLE_LOCATION_OUT="$_BASHUNIT_CONSOLE_LOCATION_OUT"$'\n'"$helper_footer"
}


function bashunit::console_results::print_failure_message() {
  local test_name=$1
  local failure_message=$2

  # Absorbed by an open bashunit::assert_once marker: see print_failed_test.
  if [ "${_BASHUNIT_ASSERT_ONCE_ACTIVE:-0}" -eq 1 ]; then
    if bashunit::assert::once_is_absorbing; then
      bashunit::assert::once_absorb_message "$failure_message" "" ""
      return 0
    fi
  fi

  local line="${_BASHUNIT_COLOR_FAILED}✗ Failed${_BASHUNIT_COLOR_DEFAULT}: $test_name${_BASHUNIT_TEST_ROW:-}"
  bashunit::console_results::value_to_slot Message: "$failure_message"
  line="$line"$'\n'"$_BASHUNIT_CONSOLE_VALUE_OUT"

  bashunit::console_results::test_location_to_slot
  line="$line$_BASHUNIT_CONSOLE_LOCATION_OUT"

  bashunit::console_results::print_line "failure" "$line"
}


_BASHUNIT_CONSOLE_VALUE_OUT=""

# Writes a label and its value into the slot. A value with several lines stands
# below the label.
function bashunit::console_results::value_to_slot() {
  local value="${_BASHUNIT_COLOR_BOLD}$2${_BASHUNIT_COLOR_DEFAULT}"
  case "$2" in
  *$'\n'*)
    bashunit::console_results::indent_to_slot "$value" "      "
    _BASHUNIT_CONSOLE_VALUE_OUT="    ${_BASHUNIT_COLOR_FAINT}${1% }${_BASHUNIT_COLOR_DEFAULT}"
    _BASHUNIT_CONSOLE_VALUE_OUT="$_BASHUNIT_CONSOLE_VALUE_OUT"$'\n'"$_BASHUNIT_CONSOLE_INDENTED_OUT"
    ;;
  *)
    value="${_BASHUNIT_COLOR_BOLD}'$2'${_BASHUNIT_COLOR_DEFAULT}"
    _BASHUNIT_CONSOLE_VALUE_OUT="    ${_BASHUNIT_COLOR_FAINT}$1${_BASHUNIT_COLOR_DEFAULT} $value"
    ;;
  esac
}

_BASHUNIT_CONSOLE_VISIBLE_OUT=""

# Writes a text into the slot the way a reader sees it: without colors and characters
# that have no width, and with one space for all kinds and numbers of spaces.
function bashunit::console_results::visible_text_to_slot() {
  # First the tabs and line ends, which go together with the colors.
  local text=${1//[$'\t\n']/ } character
  case "$text" in
  *$'\033'*)
    bashunit::str::strip_ansi_to_slot "$text"
    text=$_BASHUNIT_STR_STRIPPED_OUT
    ;;
  esac
  # Zero width space and joiners, byte order mark, soft hyphen.
  for character in $'\342\200\213' $'\342\200\214' $'\342\200\215' $'\357\273\277' $'\302\255'; do
    text=${text//$character/}
  done
  # Two kinds of no-break spaces.
  text=${text//$'\302\240'/ }
  text=${text//$'\342\200\257'/ }
  text=${text//[[:cntrl:]]/}
  while :; do
    case "$text" in *"  "*) text=${text//  / } ;; *) break ;; esac
  done
  text=${text# }
  _BASHUNIT_CONSOLE_VISIBLE_OUT=${text% }
}

_BASHUNIT_CONSOLE_INVISIBLE_OUT=""

# Writes a line into the slot when two different values look the same, such as "a b"
# and the same with a carriage return or in red.
function bashunit::console_results::invisible_difference_to_slot() {
  _BASHUNIT_CONSOLE_INVISIBLE_OUT=""
  if [ "$1" = "$2" ] || [ "${#1}" -gt 200 ] || [ "${#2}" -gt 200 ]; then
    return 0
  fi
  bashunit::console_results::visible_text_to_slot "$1"
  local first=$_BASHUNIT_CONSOLE_VISIBLE_OUT
  bashunit::console_results::visible_text_to_slot "$2"
  [ "$first" = "$_BASHUNIT_CONSOLE_VISIBLE_OUT" ] || return 0

  local hint="Spaces or invisible characters differ:" spelled
  spelled=$(
    # Any other locale has characters that are printable, but not to be seen.
    LC_ALL=C
    # Bash 3.0 prints nothing for an empty text.
    first=$(printf '%q' "$1")
    second=$(printf '%q' "$2")
    printf '%s and %s' "${first:-"''"}" "${second:-"''"}"
  )
  _BASHUNIT_CONSOLE_INVISIBLE_OUT=$'\n'"    ${_BASHUNIT_COLOR_FAINT}$hint${_BASHUNIT_COLOR_DEFAULT} $spelled"
}

# The same for a text that seems to have another one in it.
# Arguments: $1 - the text, $2 - what it should have, $3 - where: "to contain",
#            "to start with" or "to end with"
function bashunit::console_results::invisible_part_to_slot() {
  _BASHUNIT_CONSOLE_INVISIBLE_OUT=""
  if [ "${#1}" -gt 2000 ] || [ "${#2}" -gt 200 ]; then
    return 0
  fi
  # A text that has the part would not fail: this is the path of a file.
  case "$3:$1" in "to contain:"*"$2"*) return 0 ;; esac
  bashunit::console_results::visible_text_to_slot "$2"
  local part=$_BASHUNIT_CONSOLE_VISIBLE_OUT hint="Only colors, spaces or invisible characters differ."
  [ -n "$part" ] || return 0
  bashunit::console_results::visible_text_to_slot "$1"
  case "$3:$_BASHUNIT_CONSOLE_VISIBLE_OUT" in
  "to contain:"*"$part"* | "to start with:$part"* | "to end with:"*"$part")
    _BASHUNIT_CONSOLE_INVISIBLE_OUT=$'\n'"    ${_BASHUNIT_COLOR_FAINT}$hint${_BASHUNIT_COLOR_DEFAULT}"
    ;;
  esac
}

# Instead of the actual value, when the condition already says everything.
_BASHUNIT_CONSOLE_NO_ACTUAL=$'\001none'

# Arguments: $1 - name of the test, $2 - expected, $3 - condition, $4 - actual, if the
#            condition needs one, $5 and $6 - another label and value,
#            $7 - lines to print below
function bashunit::console_results::print_failed_test() {
  local function_name=$1
  local expected=$2
  local failure_condition_message=$3
  local actual=${4-$_BASHUNIT_CONSOLE_NO_ACTUAL}
  local extra_key=${5-}
  local extra_value=${6-}
  # Free-form block appended verbatim below the failure (already indented by the
  # caller). The spy assertions use it to dump the recorded call log.
  local details=${7-}

  # Absorbed by an open bashunit::assert_once marker: keep the message as the
  # no-label fallback and print nothing, so the composed assertion reports once.
  if [ "${_BASHUNIT_ASSERT_ONCE_ACTIVE:-0}" -eq 1 ]; then
    if bashunit::assert::once_is_absorbing; then
      bashunit::assert::once_absorb_message "$expected" \
        "$failure_condition_message" "$actual"
      return 0
    fi
  fi

  # Texts that were compared show a word diff (git required, opt out with
  # BASHUNIT_NO_DIFF). Between a text and what it should contain, it would only
  # mark everything as different.
  local compared=false show_diff=false
  if [ "$failure_condition_message" = "but got " ]; then
    compared=true
    bashunit::state::leave_compared_values "$expected" "$actual"
  fi
  case "$expected$actual" in
  *$'\n'*)
    if [ "$compared" = true ] && bashunit::env::is_diff_enabled && bashunit::dependencies::has_git; then
      show_diff=true
    fi
    ;;
  esac

  local display_expected=$expected
  local display_actual=$actual
  if [ "$show_diff" = true ]; then
    display_expected="$(bashunit::console_results::first_line_ellipsis "$expected")"
    display_actual="$(bashunit::console_results::first_line_ellipsis "$actual")"
  fi

  local line="${_BASHUNIT_COLOR_FAILED}✗ Failed${_BASHUNIT_COLOR_DEFAULT}: $function_name${_BASHUNIT_TEST_ROW:-}"
  bashunit::console_results::value_to_slot Expected "$display_expected"
  line="$line"$'\n'"$_BASHUNIT_CONSOLE_VALUE_OUT"
  if [ "$actual" = "$_BASHUNIT_CONSOLE_NO_ACTUAL" ]; then
    line="$line"$'\n'"    ${_BASHUNIT_COLOR_FAINT}${failure_condition_message}${_BASHUNIT_COLOR_DEFAULT}"
  else
    bashunit::console_results::value_to_slot "$failure_condition_message" "$display_actual"
    line="$line"$'\n'"$_BASHUNIT_CONSOLE_VALUE_OUT"
  fi

  if [ "$show_diff" = true ]; then
    local _expected_file _actual_file
    _expected_file="$(bashunit::temp_file diff_expected)"
    _actual_file="$(bashunit::temp_file diff_actual)"
    printf '%s\n' "$expected" >"$_expected_file"
    printf '%s\n' "$actual" >"$_actual_file"
    line="$line
$(bashunit::console_results::render_diff "$_expected_file" "$_actual_file")"
    bashunit::dependencies::run rm -f "$_expected_file" "$_actual_file"
  fi
  case "$failure_condition_message" in
  "but got ") bashunit::console_results::invisible_difference_to_slot "$expected" "$actual" ;;
  *) bashunit::console_results::invisible_part_to_slot "$expected" "$actual" "$failure_condition_message" ;;
  esac
  line="$line$_BASHUNIT_CONSOLE_INVISIBLE_OUT"

  if [ -n "$extra_key" ]; then
    bashunit::console_results::value_to_slot "$extra_key" "$extra_value"
    line="$line"$'\n'"$_BASHUNIT_CONSOLE_VALUE_OUT"
  fi

  if [ -n "$details" ]; then
    line="$line
$details"
  fi

  bashunit::console_results::test_location_to_slot
  line="$line$_BASHUNIT_CONSOLE_LOCATION_OUT"

  bashunit::console_results::print_line "failed" "$line"
}


function bashunit::console_results::print_failed_snapshot_test() {
  local function_name=$1
  local snapshot_file=$2
  local actual_content=${3-}

  local line
  line="$(printf "${_BASHUNIT_COLOR_FAILED}✗ Failed${_BASHUNIT_COLOR_DEFAULT}: %s
    ${_BASHUNIT_COLOR_FAINT}Expected to match the snapshot${_BASHUNIT_COLOR_DEFAULT}
    ${_BASHUNIT_COLOR_FAINT}Snapshot: %s${_BASHUNIT_COLOR_DEFAULT}
    ${_BASHUNIT_COLOR_FAINT}Re-record with '--snapshot-update'${_BASHUNIT_COLOR_DEFAULT}\n" \
    "$function_name${_BASHUNIT_TEST_ROW:-}" "$snapshot_file")"

  if bashunit::dependencies::has_git; then
    local actual_file="${snapshot_file}.tmp"
    echo "$actual_content" >"$actual_file"

    line="$line
$(bashunit::console_results::render_diff "$snapshot_file" "$actual_file")"
    bashunit::dependencies::run rm "$actual_file"
  else
    line="$line
$(bashunit::console_results::snapshot_line_diff \
      "$(<"$snapshot_file")" "$actual_content")"
  fi

  bashunit::console_results::test_location_to_slot
  bashunit::console_results::print_line "failed_snapshot" "$line"
}


_BASHUNIT_CONSOLE_REASON_OUT=""

# Writes what follows the name of a skipped or incomplete test into the slot.
# Arguments: $1 - the reason, if any
function bashunit::console_results::reason_to_slot() {
  _BASHUNIT_CONSOLE_REASON_OUT=""
  [ -n "$1" ] || return 0
  _BASHUNIT_CONSOLE_REASON_OUT="${_BASHUNIT_COLOR_FAINT}    $1${_BASHUNIT_COLOR_DEFAULT}"
}

function bashunit::console_results::print_skipped_test() {
  local function_name=$1
  local reason=${2-}

  local line
  line="${_BASHUNIT_COLOR_SKIPPED}↷ Skipped${_BASHUNIT_COLOR_DEFAULT}: $function_name${_BASHUNIT_TEST_ROW:-}"

  bashunit::console_results::reason_to_slot "$reason"
  bashunit::console_results::print_line "skipped" "$line$_BASHUNIT_CONSOLE_REASON_OUT"
}


function bashunit::console_results::print_incomplete_test() {
  local function_name=$1
  local pending=${2-}

  local line
  line="${_BASHUNIT_COLOR_INCOMPLETE}✒ Incomplete${_BASHUNIT_COLOR_DEFAULT}: $function_name${_BASHUNIT_TEST_ROW:-}"

  bashunit::console_results::reason_to_slot "$pending"
  bashunit::console_results::print_line "incomplete" "$line$_BASHUNIT_CONSOLE_REASON_OUT"
}


function bashunit::console_results::print_snapshot_test() {
  local function_name=$1
  local test_name
  test_name=$(bashunit::helper::normalize_test_function_name "$function_name")

  local line
  line="${_BASHUNIT_COLOR_SNAPSHOT}✎ Snapshot${_BASHUNIT_COLOR_DEFAULT}: $test_name${_BASHUNIT_TEST_ROW:-}"

  bashunit::console_results::print_line "snapshot" "$line"
}


function bashunit::console_results::print_risky_test() {
  local test_name=$1
  local duration=${2:-"0"}

  local line
  line="${_BASHUNIT_COLOR_RISKY}⚠ Risky${_BASHUNIT_COLOR_DEFAULT}: $test_name${_BASHUNIT_TEST_ROW:-}"

  local full_line=$line
  if bashunit::env::is_show_execution_time_enabled; then
    bashunit::console_results::format_duration_to_slot "$duration"
    bashunit::str::rpad_to_slot "$line" "$_BASHUNIT_CONSOLE_DURATION_OUT"
    full_line=$_BASHUNIT_STR_RPAD_OUT
  fi

  bashunit::console_results::print_line "risky" "$full_line"
}


_BASHUNIT_CONSOLE_INDENTED_OUT=""

# Indents every line of a text. It joins the lines once, because on Bash 3
# appending them one by one takes seconds for a long text.
# Arguments: $1 - the text, $2 - the indentation
function bashunit::console_results::indent_to_slot() {
  [ "$_BASHUNIT_BASH_READ_JOINS_LINES" = false ] || local LC_ALL=C
  local line count=0 lines
  lines=()
  while IFS= read -r line; do
    lines[count]="$2$line"
    count=$((count + 1))
  done <<EOF
$1
EOF
  local IFS=$'\n'
  _BASHUNIT_CONSOLE_INDENTED_OUT="${lines[*]}"
}

# Indents an output below its "Output:" label.
function bashunit::console_results::indent_output_to_slot() {
  local label="    ${_BASHUNIT_COLOR_FAINT}Output:${_BASHUNIT_COLOR_DEFAULT}"
  bashunit::console_results::indent_to_slot "$1" "      "
  _BASHUNIT_CONSOLE_INDENTED_OUT="$label"$'\n'"$_BASHUNIT_CONSOLE_INDENTED_OUT"
}

# The last error without its output, which is how the summary repeats it.
_BASHUNIT_CONSOLE_ERROR_OUT=""

# Arguments: $1 - name of the test or hook, $2 - error, $3 - what else it printed,
#            $4 - "<file>:<line>" of the error, or the running test without it
function bashunit::console_results::print_error_test() {
  local test_name=$1
  local error=$2
  local raw_output=${3:-}
  local location=${4:-}

  if [ -n "$location" ]; then
    location=$'\n'"    ${_BASHUNIT_COLOR_FAINT}at ${location}${_BASHUNIT_COLOR_DEFAULT}"
  else
    bashunit::console_results::test_location_to_slot
    location=$_BASHUNIT_CONSOLE_LOCATION_OUT
  fi

  local line="${_BASHUNIT_COLOR_FAILED}✗ Error${_BASHUNIT_COLOR_DEFAULT}: ${test_name}"
  bashunit::console_results::indent_to_slot "${_BASHUNIT_COLOR_BOLD}$error${_BASHUNIT_COLOR_DEFAULT}" "    "
  line="$line"$'\n'"$_BASHUNIT_CONSOLE_INDENTED_OUT$location"
  _BASHUNIT_CONSOLE_ERROR_OUT=$line

  if [ -n "$raw_output" ] && bashunit::env::is_show_output_on_failure_enabled; then
    bashunit::console_results::indent_output_to_slot "$raw_output"
    line="$line"$'\n'"$_BASHUNIT_CONSOLE_INDENTED_OUT"
  fi

  bashunit::console_results::print_line "error" "$line"
}


##
# Render stderr a parallel worker wrote outside any test body.
# A sequential run lets this straight through to the terminal; parallel workers
# have it captured per file so concurrent writes cannot shred the progress
# line. Attributed to the file, not a test: it is emitted where no test owns it
# (data providers, hook plumbing). Test-body stderr is merged into the captured
# stdout and still surfaces in that test's own failure block.
# Arguments: $1 - test file the worker ran, $2 - captured stderr file
##
function bashunit::console_results::print_worker_stderr() {
  local test_file="$1"
  local stderr_file="$2"

  # Not the file's output: the worker turns on job control so each test is its
  # own process group, and bash's parent-side setpgid loses a harmless race
  # against a child that already exec'd. The child set the group itself before
  # exec, so the group is right and only the diagnostic is wrong -- but bash
  # reports every errno except ESRCH, and macOS answers EPERM.
  local noise='child setpgid ('

  # Nothing but noise means no block at all, so a clean run stays quiet.
  bashunit::dependencies::run env LC_ALL=C "$GREP" -qv "$noise" "$stderr_file" || return 0

  # To stderr, which is where this text came from: on stdout it landed ahead of
  # the document `--output json|junit` promises that stream is, so a worker that
  # wrote anything to stderr -- a failing `set_up`, for one -- made the report
  # unparseable.
  printf "\n%sStderr from %s%s\n" \
    "$_BASHUNIT_COLOR_SKIPPED" "$test_file" "$_BASHUNIT_COLOR_DEFAULT" >&2
  bashunit::dependencies::run env LC_ALL=C "$GREP" -v "$noise" "$stderr_file" |
    bashunit::str::edit_bytes 's/^/|/' >&2
}
