#!/usr/bin/env bash

##
# Appends a profiling record (duration, test name, file) to PROFILE_OUTPUT_PATH.
# Uses a tab-separated, append-only line so it aggregates correctly across the
# subshells spawned by parallel runs.
# Arguments: $1 duration (ms), $2 test name, $3 test file
##
function bashunit::runner::record_profile() {
  local duration=$1
  local test_name=$2
  local test_file=$3
  printf '%s\t%s\t%s\n' "$duration" "$test_name" "$test_file" >>"$PROFILE_OUTPUT_PATH"
}

_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT=""
# Whether that error is the wrong use of an assertion.
_BASHUNIT_RUNNER_USAGE_ERROR_OUT=false
# How Bash writes the line number in front of an error in the language of the run:
# "file:<word>12: " in general, and "file: <before>12<after>" for its builtins.
_BASHUNIT_RUNNER_LINE_WORD=" line "
_BASHUNIT_RUNNER_LINE_BEFORE="line "
_BASHUNIT_RUNNER_LINE_AFTER=": "
# The one error without a line, for a script whose interpreter is missing.
_BASHUNIT_RUNNER_BAD_INTERPRETER=": bad interpreter"
_BASHUNIT_RUNNER_TRANSLATED_ERRORS=()
# How the error for a missing command ends, also in the language of the run.
_BASHUNIT_RUNNER_NOT_FOUND=("command not found")
_BASHUNIT_RUNNER_SYNTAX_ERRORS=("syntax error" "unexpected EOF")
_BASHUNIT_RUNNER_READONLY_ERRORS=("readonly variable")
# The name of SIGTERM in the messages of Bash.
_BASHUNIT_RUNNER_TERMINATED_WORD="Terminated"

# Bash translates its errors. The same catalogs give the words to look for:
# `$"..."` is translated when Bash parses it, with the TEXTDOMAIN of that moment.
# English needs none of this and starts no process.
function bashunit::runner::load_translated_errors() {
  local language translate=false IFS=:
  for language in ${LANGUAGE:-${LC_ALL:-${LC_MESSAGES:-${LANG:-C}}}}; do
    case "$language" in
    C | C.* | POSIX | en*) ;;
    *) translate=true ;;
    esac
  done
  [ "$translate" = true ] || return 0

  local translated builtin_line interpreter line
  # shellcheck disable=SC2034 # Bash reads TEXTDOMAIN to find the catalog
  translated=$(
    # The one of the user is for other catalogs.
    unset TEXTDOMAINDIR
    # Take a translation as text, since Bash 5.2.
    shopt -s noexpand_translation 2>/dev/null
    TEXTDOMAIN=libc
    eval 'printf "%s\n" $"Terminated"'
    TEXTDOMAIN=bash
    # Bash 5.3 keeps some of them without the "%s: " in front.
    eval 'printf "%s\n" $" line " $"line %d: " $"%s: %s: bad interpreter" $"bad interpreter" \
      $"%s: command not found" $"command not found" \
      $"%s: unbound variable" $"%s: readonly variable" $"%s: bad substitution" \
      $"syntax error" $"syntax error: unexpected end of file" \
      $"syntax error: unexpected end of file from command on line %d" \
      $"arithmetic syntax error: operand expected" \
      $"division by 0" $"value too great for base" $"too many arguments" \
      $"%s: integer expression expected" $"%s: integer expected" \
      $"%s: unary operator expected" $"%s: binary operator expected" \
      $"%s: cannot execute binary file" $"cannot execute binary file" $"cannot execute" \
      $"%s: cannot execute: required file not found" $"%s: is a directory" \
      $"%s: ambiguous redirect" $"ambiguous redirect"'
    TEXTDOMAIN=libc
    eval 'printf "%s\n" $"Permission denied" $"No such file or directory" \
      $"Is a directory" $"Not a directory" $"Bad file descriptor" $"Argument list too long"'
  )
  {
    IFS= read -r _BASHUNIT_RUNNER_TERMINATED_WORD
    IFS= read -r _BASHUNIT_RUNNER_LINE_WORD
    IFS= read -r builtin_line
    IFS= read -r interpreter
    IFS= read -r line
    [ "$line" = "bad interpreter" ] || interpreter=": $line"
    local found=0
    while IFS= read -r line; do
      # Without the name of the culprit, or without the details after a colon:
      # Spanish has a word for "syntax error" that it only uses in front of those.
      case "$line" in
      "%s"*) line=${line#"%s"} ;;
      *) line=${line%%:*} ;;
      esac
      if [ -n "$line" ]; then
        _BASHUNIT_RUNNER_TRANSLATED_ERRORS[${#_BASHUNIT_RUNNER_TRANSLATED_ERRORS[@]}]=$line
        # By their place in the list above.
        case "$found" in
        0 | 1) _BASHUNIT_RUNNER_NOT_FOUND[${#_BASHUNIT_RUNNER_NOT_FOUND[@]}]=$line ;;
        3) _BASHUNIT_RUNNER_READONLY_ERRORS[1]=$line ;;
        5 | 6) _BASHUNIT_RUNNER_SYNTAX_ERRORS[${#_BASHUNIT_RUNNER_SYNTAX_ERRORS[@]}]=$line ;;
        esac
      fi
      found=$((found + 1))
    done
  } <<EOF
$translated
EOF
  _BASHUNIT_RUNNER_LINE_BEFORE=${builtin_line%%"%d"*}
  _BASHUNIT_RUNNER_LINE_AFTER=${builtin_line#*"%d"}
  _BASHUNIT_RUNNER_BAD_INTERPRETER=${interpreter##*"%s"}
}

# Returns 0 when $1 holds a message with the source and line that Bash puts in
# front of its errors. Assertion output and test data can contain the same words
# without an error.
function bashunit::runner::has_shell_error_prefix() {
  case "$1" in
  *": line "[0-9]*": "* | *":$_BASHUNIT_RUNNER_LINE_WORD"[0-9]*": "*) return 0 ;;
  *": bad interpreter: "* | *"$_BASHUNIT_RUNNER_BAD_INTERPRETER: "*) return 0 ;;
  esac
  [ "${#_BASHUNIT_RUNNER_TRANSLATED_ERRORS[@]}" -gt 0 ] || return 1

  # Alone, the second pattern takes minutes on old Bash versions when it starts with
  # the number, as in Japanese, and the output is large.
  case "$1" in
  *"$_BASHUNIT_RUNNER_LINE_AFTER"*) ;;
  *) return 1 ;;
  esac
  case "$1" in
  *": $_BASHUNIT_RUNNER_LINE_BEFORE"[0-9]*"$_BASHUNIT_RUNNER_LINE_AFTER"*) return 0 ;;
  esac
  return 1
}

# The words are those of Bash 3.0 to 5.3, for example "integer expected" since
# 5.3, and "cannot execute" for a missing interpreter since 5.2.
function bashunit::runner::has_shell_error_text() {
  case "$1" in
  *"command not found"* | *"unbound variable"* | *"Permission denied"* | \
    *"No such file or directory"* | *"s a directory"* | *"Not a directory"* | \
    *"syntax error"* | *"bad substitution"* | *"division by 0"* | \
    *"Bad file descriptor"* | *"Argument list too long"* | \
    *"readonly variable"* | *"missing \`]'"* | *"cannot execute"* | \
    *"ambiguous redirect"* | *"operator expected"* | \
    *"integer expression expected"* | *"integer expected"* | \
    *"too many arguments"* | *"value too great"* | \
    *"not a valid identifier"* | *"unexpected EOF"*) return 0 ;;
  esac

  local i=0
  while [ "$i" -lt "${#_BASHUNIT_RUNNER_TRANSLATED_ERRORS[@]}" ]; do
    case "$1" in
    *"${_BASHUNIT_RUNNER_TRANSLATED_ERRORS[i]}"*) return 0 ;;
    esac
    i=$((i + 1))
  done
  return 1
}

_BASHUNIT_RUNNER_ERROR_LINE_OUT=""
_BASHUNIT_RUNNER_ERROR_LEAD_OUT=""

# A test can print a long text and not end the line before the error. On Bash 3,
# searching such a line takes seconds, so its start is split off.
# Arguments: $1 - the line of the error
function bashunit::runner::_split_long_lead() {
  _BASHUNIT_RUNNER_ERROR_LINE_OUT=$1
  _BASHUNIT_RUNNER_ERROR_LEAD_OUT=""
  if [ "${#1}" -gt 4096 ] && bashunit::runner::has_shell_error_prefix "${1:${#1}-4096}"; then
    _BASHUNIT_RUNNER_ERROR_LINE_OUT=${1:${#1}-4096}
    _BASHUNIT_RUNNER_ERROR_LEAD_OUT=${1:0:${#1}-4096}
  fi
}

# Sets _BASHUNIT_RUNNER_RUNTIME_ERROR_OUT to the first line of $1 that is an error
# of the shell. Extracted from that line, not from the whole capture: a test can
# fail an assertion as well, and that text stands before the error.
# Arguments: $1 - the output, $2 - "last" for the last such line
function bashunit::runner::_scan_diagnostic_lines() {
  local line
  while IFS= read -r line; do
    case "$line" in
    # A language that is not installed: only a warning, although it ends with the
    # text of an error. French has a space in front of the colon.
    *" setlocale: LC_"* | *" setlocale : LC_"*) continue ;;
    # The code that Bash quotes below a syntax error.
    *": \`"*"'") continue ;;
    esac
    if bashunit::runner::has_shell_error_prefix "$line" &&
      bashunit::runner::has_shell_error_text "$line"; then
      bashunit::runner::_split_long_lead "$line"
      _BASHUNIT_RUNNER_RUNTIME_ERROR_OUT="${_BASHUNIT_RUNNER_ERROR_LINE_OUT#*: }"
      [ "${2:-}" = last ] || return 0
    fi
  done <<EOF
$1
EOF
}

# Writes the last error of the shell in an output into _BASHUNIT_RUNNER_RUNTIME_ERROR_OUT,
# or nothing.
function bashunit::runner::last_error_to_slot() {
  _BASHUNIT_RUNNER_RUNTIME_ERROR_OUT=""
  bashunit::runner::_scan_diagnostic_lines "$1" last
}

_BASHUNIT_RUNNER_ERROR_TEXT_OUT=""
_BASHUNIT_RUNNER_ERROR_LOCATION_OUT=""
_BASHUNIT_RUNNER_ERROR_OUTPUT_OUT=""

# Splits an error of the shell into what went wrong and where. For
# "deploy.sh: line 3: kubectl: command not found" that is "kubectl: command not
# found" and "deploy.sh:3". The place stays empty when the error names none.
# Arguments: $1 - the error, as detect_runtime_error found it, $2 - the output that
#            holds it, $3 - the test file
function bashunit::runner::locate_error() {
  local error=$1
  _BASHUNIT_RUNNER_ERROR_TEXT_OUT=$error
  _BASHUNIT_RUNNER_ERROR_LOCATION_OUT=""
  _BASHUNIT_RUNNER_ERROR_LEAD_OUT=""

  # The wrong use of an assertion names no place, and its line is already gone.
  local searching=true
  if [ -z "$error" ] || [ "$_BASHUNIT_RUNNER_USAGE_ERROR_OUT" = true ]; then
    searching=false
  fi

  local line count=0 position="" lines
  lines=()
  while IFS= read -r line; do
    case "$searching $line" in
    "true "*": $error") position=$count searching=false ;;
    esac
    lines[count]=$line
    count=$((count + 1))
  done <<EOF
$2
EOF
  if [ -n "$position" ]; then
    bashunit::runner::_split_diagnostic "${lines[position]}" "$3"
    if bashunit::runner::is_simple_progress_output "$_BASHUNIT_RUNNER_ERROR_LEAD_OUT" ||
      [ -z "$_BASHUNIT_RUNNER_ERROR_LEAD_OUT" ]; then
      unset "lines[position]"
    else
      lines[position]=$_BASHUNIT_RUNNER_ERROR_LEAD_OUT
    fi
  fi

  # Joined once: appending the lines one by one is slow on Bash 3.
  local IFS=$'\n'
  bashunit::str::trim_newlines_to_slot "${lines[*]-}"
  _BASHUNIT_RUNNER_ERROR_OUTPUT_OUT=$_BASHUNIT_STR_TRIMMED_OUT
  bashunit::runner::_suggest_function
}

# The last missing name and what it was taken for. It often is the same in all tests of
# a file, and the next file brings other functions.
_BASHUNIT_RUNNER_MISSING_NAME=""
_BASHUNIT_RUNNER_MEANT_NAME=""

function bashunit::runner::forget_missing_function() {
  _BASHUNIT_RUNNER_MISSING_NAME=""
}

# Adds the function that was probably meant to an error such as "assert_equal: command
# not found".
function bashunit::runner::_suggest_function() {
  local ending name=""
  for ending in "${_BASHUNIT_RUNNER_NOT_FOUND[@]}"; do
    case "$_BASHUNIT_RUNNER_ERROR_TEXT_OUT" in
    ?*"$ending") name=${_BASHUNIT_RUNNER_ERROR_TEXT_OUT%"$ending"} ;;
    esac
  done
  # French has a space in front of the colon.
  name=${name% }
  name=${name%:}
  name=${name% }
  case "$name" in '' | *[[:space:]/]*) return 0 ;; esac

  if [ "$name" != "$_BASHUNIT_RUNNER_MISSING_NAME" ]; then
    _BASHUNIT_RUNNER_MISSING_NAME=$name
    _BASHUNIT_RUNNER_MEANT_NAME=$(bashunit::suggest::closest_function "$name")
  fi
  if [ -n "$_BASHUNIT_RUNNER_MEANT_NAME" ]; then
    _BASHUNIT_RUNNER_ERROR_TEXT_OUT="$_BASHUNIT_RUNNER_ERROR_TEXT_OUT, did you mean \
'$_BASHUNIT_RUNNER_MEANT_NAME'?"
  fi
}

# Splits one line, "<lead><file>: <context: >line <n>: <text>". The lead is what the
# test printed before without ending the line.
# Arguments: $1 - the line, $2 - the test file
function bashunit::runner::_split_diagnostic() {
  bashunit::runner::_split_long_lead "$1"
  local line=$_BASHUNIT_RUNNER_ERROR_LINE_OUT far_lead=$_BASHUNIT_RUNNER_ERROR_LEAD_OUT
  _BASHUNIT_RUNNER_ERROR_LEAD_OUT=""

  local word head="" number="" text=""
  for word in "line " "${_BASHUNIT_RUNNER_LINE_WORD# }" "$_BASHUNIT_RUNNER_LINE_BEFORE"; do
    head=${line%%": $word"[0-9]*}
    [ "$head" != "$line" ] || continue
    text=${line#"$head: $word"}
    number=${text%%[!0-9]*}
    text=${text#"$number"}
    # In Japanese, a builtin has the word only behind the number.
    if [ -z "$word" ] && [ "${text#"$_BASHUNIT_RUNNER_LINE_AFTER"}" = "$text" ]; then
      number=""
      continue
    fi
    text=${text#"$_BASHUNIT_RUNNER_LINE_AFTER"}
    text=${text#: }
    break
  done
  if [ -z "$number" ]; then
    head=${line%%: *}
    text=${line#"$head: "}
  fi

  local context=""
  case "$head" in
  *": eval" | *": command substitution" | *": -c")
    context="${head##*: }: "
    head=${head%: *}
    ;;
  esac

  local file=$head
  while [ -n "$file" ]; do
    if bashunit::runner::is_own_source "$file"; then
      file=""
    elif [ "$file" = "$2" ] || [ -f "$file" ] || [ -f "${BASHUNIT_WORKING_DIR:-.}/$file" ]; then
      break
    else
      file=${file#?}
    fi
  done
  if [ -z "$file" ]; then
    _BASHUNIT_RUNNER_ERROR_TEXT_OUT=$1
    return 0
  fi
  if [ -n "$number" ] && [ "$file" != "$2" ] && ! bashunit::runner::_line_can_cause "$file:$number" "$text"; then
    _BASHUNIT_RUNNER_ERROR_TEXT_OUT="${line#"${head%"$file"}"}"
  else
    _BASHUNIT_RUNNER_ERROR_TEXT_OUT="$context$text"
    _BASHUNIT_RUNNER_ERROR_LOCATION_OUT=${number:+$file:$number}
  fi
  _BASHUNIT_RUNNER_ERROR_LEAD_OUT="$far_lead${head%"$file"}"
}

# An error can only point into bashunit itself: one built file, or src/.
function bashunit::runner::is_own_source() {
  local own=${BASH_SOURCE[0]%/runner/diagnostics.sh}
  case "$1" in
  "$own" | "$own"/* | "$0") return 0 ;;
  esac
  return 1
}

# The path of an error is relative to the folder of that moment, so the same name
# can be another file here. Then its line hardly names what failed.
# Arguments: $1 - "<file>:<line>", $2 - the text of the error
function bashunit::runner::_line_can_cause() {
  case "$2" in
  *": command not found") ;;
  *) return 0 ;;
  esac
  bashunit::runner::source_line_to_slot "$1"
  case "$_BASHUNIT_RUNNER_SOURCE_LINE_OUT" in
  *"${2%%: *}"* | *[\$\`\\]*) return 0 ;;
  esac
  return 1
}

# Like locate_error, for a hook or a file that cannot be loaded: the error is the
# one in what it printed, or everything it printed.
# Arguments: $1 - its output, $2 - the output that includes it, $3 - the test file,
#            $4 - "source" for a file or a data provider
function bashunit::runner::locate_hook_error() {
  _BASHUNIT_RUNNER_USAGE_ERROR_OUT=false
  if bashunit::runner::_split_usage_error "$1"; then
    local usage_error=$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT
    bashunit::runner::_split_usage_error "$2" || _BASHUNIT_RUNNER_RUNTIME_OUTPUT_OUT=$2
    bashunit::runner::locate_error "$usage_error" "$_BASHUNIT_RUNNER_RUNTIME_OUTPUT_OUT" "$3"
    return 0
  fi

  # A hook ends at the command that fails, and a file at a syntax error, so that is the
  # last one. After other errors a file goes on, and the first can cause the others.
  bashunit::runner::last_error_to_slot "$1"
  if [ "${4:-}" = source ] && ! bashunit::runner::_is_syntax_error "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT"; then
    if [ -n "$_BASHUNIT_RUNNER_LOAD_ERROR" ]; then
      _BASHUNIT_RUNNER_RUNTIME_ERROR_OUT=$_BASHUNIT_RUNNER_LOAD_ERROR
    else
      bashunit::runner::_scan_diagnostic_lines "$1"
    fi
  fi
  if [ -n "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT" ]; then
    bashunit::runner::locate_error "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT" "$2" "$3"
    return 0
  fi

  _BASHUNIT_RUNNER_ERROR_TEXT_OUT=$1
  _BASHUNIT_RUNNER_ERROR_LOCATION_OUT=""
  _BASHUNIT_RUNNER_ERROR_OUTPUT_OUT=""
  if [ "$1" != "$2" ]; then
    _BASHUNIT_RUNNER_ERROR_OUTPUT_OUT="$(bashunit::runner::extract_assertion_runtime_output "$2" "$1")"
  fi
}

# Writes what went wrong, its place and what else the test printed into the slots of
# locate_error.
# Arguments: $1 - test file, $2 - runtime error, $3 - what the test printed, $4 - exit code,
#            $5 - the hook that failed, if any, $6 - its message, $7 - whether the test timed
#            out, $8 - its failed assertions, $9 - the line of the first one
function bashunit::runner::explain_error() {
  local test_file=$1 runtime_error=$2 runtime_output=$3 test_exit_code=$4
  local hook_failure=$5 hook_message=$6 timed_out=$7 failed_assertions=$8 failure_line=$9

  # The console has just shown them, and the summary repeats them below the error.
  if [ -n "$failed_assertions" ]; then
    runtime_output="$(bashunit::runner::extract_assertion_runtime_output "$runtime_output" "$failed_assertions")"
  fi
  if [ "$timed_out" = true ]; then
    bashunit::runner::drop_stop_message_to_slot "$runtime_output"
    runtime_output=$_BASHUNIT_RUNNER_STOPPED_OUTPUT_OUT
  fi
  if [ -n "$hook_message" ] && { [ -n "$hook_failure" ] || [ -z "$runtime_error" ]; }; then
    bashunit::runner::locate_hook_error "$hook_message" "$runtime_output" "$test_file"
  else
    bashunit::runner::locate_error "$runtime_error" "$runtime_output" "$test_file"
  fi
  local error_message=$_BASHUNIT_RUNNER_ERROR_TEXT_OUT
  local location=$_BASHUNIT_RUNNER_ERROR_LOCATION_OUT
  if [ "$_BASHUNIT_RUNNER_USAGE_ERROR_OUT" = true ] && [ -z "$hook_failure" ] && [ -n "$failure_line" ]; then
    location="$test_file:$failure_line"
  fi

  # When the test was killed by a signal (or timed out), replace an empty or
  # generic "Killed" message with a specific cause.
  if [ -z "$hook_failure" ]; then
    local kill_message
    kill_message=$(bashunit::runner::classify_kill_signal "$test_exit_code")
    if [ -n "$kill_message" ]; then
      case "$error_message" in
      '' | *[Kk]illed* | *[Tt]erminated*) error_message="$kill_message" ;;
      esac
    fi
  fi

  # A test that exceeded BASHUNIT_TEST_TIMEOUT gets a clear, specific message.
  if [ "$timed_out" = "true" ]; then
    local command=$_BASHUNIT_RUNNER_STOPPED_COMMAND_OUT
    error_message="Test timed out after ${_BASHUNIT_RUNNER_TIMEOUT_SECS}s${command:+, last command: '$command'}"
    location=$_BASHUNIT_RUNNER_STOPPED_LOCATION_OUT
  fi
  if [ -z "$error_message" ]; then
    local failed_command=""
    if [ -s "$_BASHUNIT_STATE_FAILURE_MARKER.command" ]; then
      bashunit::runner::read_failed_command "$_BASHUNIT_STATE_FAILURE_MARKER.command"
      failed_command=$_BASHUNIT_RUNNER_STOPPED_COMMAND_OUT
      location=$_BASHUNIT_RUNNER_STOPPED_LOCATION_OUT
    fi
    if [ -n "$failed_command" ]; then
      error_message="The command '$failed_command' failed with exit code $test_exit_code"
    else
      error_message="The last command of the test failed with exit code $test_exit_code"
    fi
  fi
  _BASHUNIT_RUNNER_ERROR_TEXT_OUT=$error_message
  _BASHUNIT_RUNNER_ERROR_LOCATION_OUT=$location
}

function bashunit::runner::halt_if_stop_on_failure() {
  bashunit::env::is_stop_on_failure_enabled || return 0

  if bashunit::parallel::is_enabled; then
    bashunit::parallel::mark_stop_on_failure
  else
    _BASHUNIT_STOP_REQUESTED=true
  fi
}

# Whether an output reports the wrong use of an assertion. Elsewhere than at the start
# of a line, a text quotes it.
function bashunit::runner::has_usage_error() {
  case $'\n'"$1" in *$'\n'"bashunit: assertion usage error: "*) return 0 ;; esac
  return 1
}

function bashunit::runner::_is_syntax_error() {
  bashunit::runner::_has_any_of "$1" "${_BASHUNIT_RUNNER_SYNTAX_ERRORS[@]}"
}

function bashunit::runner::_is_readonly_error() {
  bashunit::runner::_has_any_of "$1" "${_BASHUNIT_RUNNER_READONLY_ERRORS[@]}"
}

# Arguments: $1 - a text, $@ - words to look for
function bashunit::runner::_has_any_of() {
  local text=$1 words
  shift
  for words in "$@"; do
    case "$text" in *"$words"*) return 0 ;; esac
  done
  return 1
}

# Whether an output has an error of the shell or the wrong use of an assertion.
function bashunit::runner::has_error() {
  _BASHUNIT_RUNNER_RUNTIME_ERROR_OUT=""
  bashunit::runner::has_usage_error "$1" || bashunit::runner::_scan_diagnostic_lines "$1"
  bashunit::runner::has_usage_error "$1" || [ -n "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT" ]
}

# Takes the wrong use of an assertion out of an output, into the slots of
# detect_runtime_error. Returns 1 when there is none.
function bashunit::runner::_split_usage_error() {
  local usage_prefix="bashunit: assertion usage error: "
  bashunit::runner::has_usage_error "$1" || return 1

  _BASHUNIT_RUNNER_USAGE_ERROR_OUT=false
  local line count=0 lines
  lines=()
  while IFS= read -r line; do
    case "$line" in
    "$usage_prefix"*)
      # The message starts with a line end. It is an empty line when the test had
      # ended its last line itself.
      if [ "$count" -gt 0 ] && [ -z "${lines[count - 1]}" ]; then
        count=$((count - 1))
        unset "lines[count]"
      fi
      if [ "$_BASHUNIT_RUNNER_USAGE_ERROR_OUT" = false ]; then
        _BASHUNIT_RUNNER_RUNTIME_ERROR_OUT=${line#"$usage_prefix"}
        _BASHUNIT_RUNNER_USAGE_ERROR_OUT=true
        continue
      fi
      ;;
    esac
    lines[count]=$line
    count=$((count + 1))
  done <<EOF
$1
EOF
  local IFS=$'\n'
  _BASHUNIT_RUNNER_RUNTIME_OUTPUT_OUT="${lines[*]-}"
}

# Writes the detected runtime-error message (empty when none) into
# _BASHUNIT_RUNNER_RUNTIME_ERROR_OUT and display-safe output into
# _BASHUNIT_RUNNER_RUNTIME_OUTPUT_OUT. Return-slot form avoids a per-test fork
# on the hot path.
# Arguments: $1 runtime_output
function bashunit::runner::detect_runtime_error() {
  local runtime_output=$1
  local exit_code=${2:-0}
  _BASHUNIT_RUNNER_RUNTIME_ERROR_OUT=""
  _BASHUNIT_RUNNER_RUNTIME_OUTPUT_OUT=$runtime_output
  _BASHUNIT_RUNNER_USAGE_ERROR_OUT=false

  if bashunit::runner::_split_usage_error "$runtime_output"; then
    return
  fi

  # The whole output first, because reading it line by line is slow.
  if bashunit::runner::has_shell_error_prefix "$runtime_output" &&
    bashunit::runner::has_shell_error_text "$runtime_output"; then
    bashunit::runner::_scan_diagnostic_lines "$runtime_output"
    if [ -n "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT" ]; then
      return
    fi
  fi

  # The error can be silenced, or in a language that the run does not use. The
  # shell reserves 127 for "could not find it" and 126 for "could not run it".
  case "$exit_code" in
  127) _BASHUNIT_RUNNER_RUNTIME_ERROR_OUT="command not found (exit code 127)" ;;
  126) _BASHUNIT_RUNNER_RUNTIME_ERROR_OUT="not executable (exit code 126)" ;;
  esac

  # Under --sandbox the shim recorded the blocked command in a file, so this
  # holds even mid-test -- the scans above only see the LAST command's exit
  # code, and a test that redirects stderr hides the message entirely. Without
  # it, `curl …` followed by a passing assertion is a green test that never
  # reached the network it believed it did.
  if bashunit::sandbox::violation_of_test; then
    local blocked=$_BASHUNIT_SANDBOX_COMMAND_OUT
    _BASHUNIT_RUNNER_RUNTIME_ERROR_OUT="Sandbox: '$blocked' is not mocked and"
    _BASHUNIT_RUNNER_RUNTIME_ERROR_OUT="$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT not"
    _BASHUNIT_RUNNER_RUNTIME_ERROR_OUT="$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT allowed."
    _BASHUNIT_RUNNER_RUNTIME_ERROR_OUT="$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT Mock it with"
    _BASHUNIT_RUNNER_RUNTIME_ERROR_OUT="$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT bashunit::mock,"
    _BASHUNIT_RUNNER_RUNTIME_ERROR_OUT="$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT or run with"
    _BASHUNIT_RUNNER_RUNTIME_ERROR_OUT="$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT --sandbox-allow $blocked."
  fi
}

# Like detect_runtime_error for one attempt of a test, but without an error that
# only a failed assertion quotes: a test can capture it on purpose and compare it.
# Arguments: $1 - the encoded result, $2 - the output of the test, $3 - its exit code
function bashunit::runner::detect_attempt_error() {
  bashunit::runner::detect_runtime_error "$2" "$3"
  if [ -z "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT" ] || [ "$_BASHUNIT_STATE_COUNTS_FAILED_OUT" -eq 0 ]; then
    return 0
  fi

  local display_output=$_BASHUNIT_RUNNER_RUNTIME_OUTPUT_OUT unquoted
  bashunit::runner::decode_subshell_output "$1"
  bashunit::state::plain_output_to_slot "$_BASHUNIT_RUNNER_SUBSHELL_OUTPUT_OUT"
  unquoted="$(bashunit::runner::extract_assertion_runtime_output "$2" "$_BASHUNIT_STATE_PLAIN_OUTPUT_OUT")"
  bashunit::runner::detect_runtime_error "$unquoted" "$3"
  _BASHUNIT_RUNNER_RUNTIME_OUTPUT_OUT=$display_output
}

##
# Maps a process exit code to a human-readable description when it indicates the
# test was killed by a signal (128 + signal) or timed out. Returns an empty
# string for ordinary exit codes. Bash 3.0+ compatible.
# Arguments: $1 exit code
##
function bashunit::runner::classify_kill_signal() {
  local code=$1

  case "$code" in
  124) printf 'Timed out (killed by `timeout`)' ;;
  130) printf 'Interrupted (SIGINT)' ;;
  137) printf 'Killed (SIGKILL — out of memory or forced termination)' ;;
  143) printf 'Terminated (SIGTERM — e.g. a timeout)' ;;
  *)
    # Generic "killed by signal N" for other 128+N codes (signals 1..64)
    case "$code" in
    '' | *[!0-9]*) return 0 ;;
    esac
    if [ "$code" -gt 128 ] && [ "$code" -le 192 ]; then
      printf 'Killed by signal %s' "$((code - 128))"
    fi
    ;;
  esac
}

function bashunit::runner::print_verbose_test_summary() {
  local test_file=$1
  local fn_name=$2
  local duration=$3
  local raw_text=$4
  local test_execution_result=$5

  if bashunit::env::is_simple_output_enabled; then
    echo ""
  fi

  printf '%*s\n' "$TERMINAL_WIDTH" '' | bashunit::dependencies::run tr ' ' '='
  printf "%s\n" "File:     $test_file"
  printf "%s\n" "Function: $fn_name"
  printf "%s\n" "Duration: $duration ms"
  [ -n "$raw_text" ] && printf "%s" "Raw text: $raw_text"
  printf "%s\n" "$test_execution_result"
  printf '%*s\n' "$TERMINAL_WIDTH" '' | bashunit::dependencies::run tr ' ' '-'
}

function bashunit::runner::render_running_file_header() {
  local script="$1"
  local force="${2:-false}"

  bashunit::internal_log "Running file" "$script"

  if [ "$force" != true ] && bashunit::parallel::is_enabled; then
    return
  fi

  # Suppress file headers in failures-only mode
  if bashunit::env::is_failures_only_enabled; then
    return
  fi

  # Suppress file headers in no-progress mode
  if bashunit::env::is_no_progress_enabled; then
    return
  fi

  if bashunit::env::is_tap_stream_enabled; then
    printf "# %s\n" "$script"
  elif bashunit::env::is_machine_output_enabled; then
    return
  elif ! bashunit::env::is_simple_output_enabled; then
    if bashunit::env::is_verbose_enabled; then
      printf "\n${_BASHUNIT_COLOR_BOLD}%s${_BASHUNIT_COLOR_DEFAULT}\n" "Running $script"
    else
      printf "${_BASHUNIT_COLOR_BOLD}%s${_BASHUNIT_COLOR_DEFAULT}\n" "Running $script"
    fi
  elif bashunit::env::is_verbose_enabled; then
    printf "\n\n${_BASHUNIT_COLOR_BOLD}%s${_BASHUNIT_COLOR_DEFAULT}" "Running $script"
  fi
}
