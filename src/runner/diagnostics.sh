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
# How Bash writes the line number in front of an error in the language of the run:
# "file:<word>12: " in general, and "file: <before>12<after>" for its builtins.
_BASHUNIT_RUNNER_LINE_WORD=" line "
_BASHUNIT_RUNNER_LINE_BEFORE="line "
_BASHUNIT_RUNNER_LINE_AFTER=": "
_BASHUNIT_RUNNER_TRANSLATED_ERRORS=()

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

  local translated builtin_line line
  # shellcheck disable=SC2034 # Bash reads TEXTDOMAIN to find the catalog
  translated=$(
    # The one of the user is for other catalogs.
    unset TEXTDOMAINDIR
    # Take a translation as text, since Bash 5.2.
    shopt -s noexpand_translation 2>/dev/null
    TEXTDOMAIN=bash
    # Bash 5.3 keeps some of them without the "%s: " in front.
    eval 'printf "%s\n" $" line " $"line %d: " \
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
    IFS= read -r _BASHUNIT_RUNNER_LINE_WORD
    IFS= read -r builtin_line
    while IFS= read -r line; do
      # Without the name of the culprit, or without the details after a colon:
      # Spanish has a word for "syntax error" that it only uses in front of those.
      case "$line" in
      "%s"*) line=${line#"%s"} ;;
      *) line=${line%%:*} ;;
      esac
      if [ -n "$line" ]; then
        _BASHUNIT_RUNNER_TRANSLATED_ERRORS[${#_BASHUNIT_RUNNER_TRANSLATED_ERRORS[@]}]=$line
      fi
    done
  } <<EOF
$translated
EOF
  _BASHUNIT_RUNNER_LINE_BEFORE=${builtin_line%%"%d"*}
  _BASHUNIT_RUNNER_LINE_AFTER=${builtin_line#*"%d"}
}

# Returns 0 when $1 holds a message with the source and line that Bash puts in
# front of its errors. Assertion output and test data can contain the same words
# without an error.
function bashunit::runner::has_shell_error_prefix() {
  case "$1" in
  *": line "[0-9]*": "* | *":$_BASHUNIT_RUNNER_LINE_WORD"[0-9]*": "*) return 0 ;;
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

# Sets _BASHUNIT_RUNNER_RUNTIME_ERROR_OUT to the first line of $1 that is an error
# of the shell. Extracted from that line, not from the whole capture: a test can
# fail an assertion as well, and that text stands before the error.
function bashunit::runner::_scan_diagnostic_lines() {
  local line
  while IFS= read -r line; do
    case "$line" in
    # A language that is not installed: only a warning, although it ends with the
    # text of an error. French has a space in front of the colon.
    *" setlocale: LC_"* | *" setlocale : LC_"*) continue ;;
    esac
    if bashunit::runner::has_shell_error_prefix "$line" &&
      bashunit::runner::has_shell_error_text "$line"; then
      _BASHUNIT_RUNNER_RUNTIME_ERROR_OUT="${line#*: }"
      return
    fi
  done <<EOF
$1
EOF
}

##
function bashunit::runner::halt_if_stop_on_failure() {
  bashunit::env::is_stop_on_failure_enabled || return 0

  if bashunit::parallel::is_enabled; then
    bashunit::parallel::mark_stop_on_failure
  else
    _BASHUNIT_STOP_REQUESTED=true
  fi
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

  local usage_prefix="bashunit: assertion usage error: "
  local usage_marker=$'\n'"$usage_prefix"
  local usage_before=""
  local usage_rest=""
  local usage_found=false
  case "$runtime_output" in
  "$usage_prefix"*)
    usage_rest=${runtime_output#"$usage_prefix"}
    usage_found=true
    ;;
  *"$usage_marker"*)
    usage_before=${runtime_output%%"$usage_marker"*}
    usage_rest=${runtime_output#*"$usage_marker"}
    usage_found=true
    ;;
  esac

  if [ "$usage_found" = true ]; then
    local usage_error=${usage_rest%%$'\n'*}
    local usage_after=""
    if [ "$usage_rest" != "$usage_error" ]; then
      usage_after=${usage_rest#*$'\n'}
    fi
    _BASHUNIT_RUNNER_RUNTIME_ERROR_OUT=$usage_error
    if [ -n "$usage_before" ] && [ -n "$usage_after" ]; then
      _BASHUNIT_RUNNER_RUNTIME_OUTPUT_OUT="$usage_before
$usage_after"
    elif [ -n "$usage_before" ]; then
      _BASHUNIT_RUNNER_RUNTIME_OUTPUT_OUT=$usage_before
    else
      _BASHUNIT_RUNNER_RUNTIME_OUTPUT_OUT=$usage_after
    fi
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
  local test_execution_result=$4

  if bashunit::env::is_simple_output_enabled; then
    echo ""
  fi

  printf '%*s\n' "$TERMINAL_WIDTH" '' | tr ' ' '='
  printf "%s\n" "File:     $test_file"
  printf "%s\n" "Function: $fn_name"
  printf "%s\n" "Duration: $duration ms"
  local raw_text=${test_execution_result%%##ASSERTIONS_*}
  [ -n "$raw_text" ] && printf "%s" "Raw text: $raw_text"
  printf "%s\n" "##ASSERTIONS_${test_execution_result#*##ASSERTIONS_}"
  printf '%*s\n' "$TERMINAL_WIDTH" '' | tr ' ' '-'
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

  if bashunit::env::is_tap_output_enabled; then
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
