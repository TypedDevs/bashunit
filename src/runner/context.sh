#!/usr/bin/env bash

##
# Returns to the directory bashunit was started from, undoing any `cd` a test
# file performed in `set_up_before_script`.
#
# A failure here is not recoverable: every later test file is discovered and
# sourced through a path relative to this directory, so silently staying put
# would drop the remaining files from the run without a single error. Abort
# loudly instead.
#
# Arguments: $1 (optional) directory to restore, defaults to BASHUNIT_WORKING_DIR
##
function bashunit::runner::restore_workdir() {
  local target="${1:-${BASHUNIT_WORKING_DIR:-}}"
  if cd "$target" 2>/dev/null; then
    return 0
  fi

  printf "%sError: cannot restore the working directory '%s'. Aborting run.%s\n" \
    "${_BASHUNIT_COLOR_FAILED:-}" "$target" "${_BASHUNIT_COLOR_DEFAULT:-}" >&2
  exit 1
}

##
# Whether the running Bash has a reliable `set -o pipefail`. While it is on,
# Bash 3.0 reports any failing external command or subshell as a success, which
# makes `--strict` unsound; on 3.0 we fall back to `set -eu` without pipefail.
# Returns: 0 when pipefail is reliable (Bash >= 3.1), 1 otherwise.
##
function bashunit::runner::_supports_reliable_pipefail() {
  if [ "${BASH_VERSINFO[0]:-0}" -gt 3 ]; then
    return 0
  fi
  [ "${BASH_VERSINFO[0]:-0}" -eq 3 ] && [ "${BASH_VERSINFO[1]:-0}" -ge 1 ]
}

# Turns pipefail on where it can be trusted, and off where it cannot.
function bashunit::runner::set_reliable_pipefail() {
  if bashunit::runner::_supports_reliable_pipefail; then
    set -o pipefail
  else
    set +o pipefail
  fi
}

# Applies the shell mode of a test: strict, errexit when its file asks for it, or neither.
# Bash does not tell which command ended a test, so a trap notes it.
function bashunit::runner::set_shell_mode() {
  set +euo pipefail
  if bashunit::env::is_strict_mode_enabled; then
    set -u
    bashunit::runner::set_reliable_pipefail
  elif [ "$_BASHUNIT_PROVIDER_MAP_ERREXIT" != true ]; then
    return 0
  fi
  # The file can have set such a trap itself. The first words of this one still see the command,
  # and up to Bash 5.0, a second line would count for the line of the command.
  if [ -z "$_BASHUNIT_RUNNER_FILE_ERR_TRAP" ]; then
    set -E
    trap 'for _BASHUNIT_FAILED in "${#PIPESTATUS[@]} $BASH_COMMAND"; do break; done; bashunit::runner::note_failure' ERR
  fi
  set -e
}

# Caches BASHUNIT_COVERAGE into _BASHUNIT_COVERAGE_ON ("1"|"0") so hot-path checks
# avoid a function dispatch per call. Call once after arg parsing; tests that
# toggle BASHUNIT_COVERAGE mid-run must call this again to refresh.
function bashunit::runner::sync_coverage_flag() {
  if [ "${BASHUNIT_COVERAGE-}" = "true" ]; then
    _BASHUNIT_COVERAGE_ON=1
  else
    _BASHUNIT_COVERAGE_ON=0
  fi
}

function bashunit::runner::source_login_shell_profiles() {
  # shellcheck disable=SC1091
  [ -f /etc/profile ] && source /etc/profile 2>/dev/null || true
  # shellcheck disable=SC1090
  [ -f ~/.bash_profile ] && source ~/.bash_profile 2>/dev/null || true
  # shellcheck disable=SC1090
  [ -f ~/.bash_login ] && source ~/.bash_login 2>/dev/null || true
  # shellcheck disable=SC1090
  [ -f ~/.profile ] && source ~/.profile 2>/dev/null || true
}

# Names the code that runs now, for the place of a failure in it. The place itself is
# looked up when it is needed, because that costs a subshell.
# Arguments: $1 - a test or a hook of the file, empty while the file loads, $2 - the file
function bashunit::runner::set_location_of() {
  _BASHUNIT_TEST_LOCATION="" _BASHUNIT_TEST_FAILURE_LINE=""
  _BASHUNIT_TEST_LOCATION_FN=$1
  _BASHUNIT_TEST_LOCATION_FILE=$2
}

function bashunit::runner::export_test_identity() {
  local test_file=$1
  local fn_name=$2
  bashunit::helper::generate_id "$fn_name"
  local file_ordinal=${_BASHUNIT_REPORTS_FILE_ORDINAL:-0}
  local test_ordinal=${_BASHUNIT_RUNNER_RESULT_ORDINAL:-0}
  export BASHUNIT_CURRENT_TEST_ID="${_BASHUNIT_HELPER_ID_OUT}_${file_ordinal}_${test_ordinal}"
  bashunit::runner::set_location_of "$fn_name" "$test_file"
  export _BASHUNIT_TEST_LOCATION
  if [ "${_BASHUNIT_COVERAGE_ON:-0}" = 1 ]; then
    export _BASHUNIT_COVERAGE_CURRENT_TEST_FILE="$test_file"
    export _BASHUNIT_COVERAGE_CURRENT_TEST_FN="$fn_name"
  fi
}

# Resolve the test location lazily because definition lookup forks.
# A caller in a capture subshell loses the cache, so a later lookup repeats
# correctly without adding work to passing tests.
function bashunit::runner::ensure_test_location() {
  if [ -n "${_BASHUNIT_TEST_LOCATION:-}" ]; then
    return 0
  fi

  if [ -z "${_BASHUNIT_TEST_LOCATION_FN:-}" ]; then
    return 0
  fi

  bashunit::runner::resolve_test_location \
    "${_BASHUNIT_TEST_LOCATION_FILE:-}" "$_BASHUNIT_TEST_LOCATION_FN"
}

_BASHUNIT_RUNNER_FUNCTION_LOCATION_OUT=""

# Writes "<file>:<line>" of a function into _BASHUNIT_RUNNER_FUNCTION_LOCATION_OUT.
# Arguments: $1 - function, $2 - file to name when there is no such function
function bashunit::runner::function_location_to_slot() {
  local definition
  definition="$(bashunit::helper::function_places "$2" "$1")" || true
  definition=${definition#* }
  _BASHUNIT_RUNNER_FUNCTION_LOCATION_OUT=$2
  case "$definition" in
  [0-9]*' '*) _BASHUNIT_RUNNER_FUNCTION_LOCATION_OUT="${definition#* }:${definition%% *}" ;;
  esac
}

##
# Resolves "<test_file>:<line>" for a test function and writes it into the
# global _BASHUNIT_TEST_LOCATION, using `declare -F` under `extdebug` to read
# the definition line. Falls back to just the file path when the line cannot be
# determined. Bash 3.0+ compatible. Writes a global slot (no extra subshell).
# Arguments: $1 test file, $2 function name
##
function bashunit::runner::resolve_test_location() {
  local test_file=$1
  local fn_name=$2

  local def line=""
  def="$(bashunit::helper::function_places "$test_file" "$fn_name")" || true
  if [ -n "$def" ]; then
    line=${def#* }
    line=${line%% *}
  fi

  if [ -n "$line" ]; then
    _BASHUNIT_TEST_LOCATION="${test_file}:${line}"
  else
    _BASHUNIT_TEST_LOCATION="$test_file"
  fi
}

_BASHUNIT_RUNNER_INTERP_OUT=""

# Writes the interpolated test-function name into _BASHUNIT_RUNNER_INTERP_OUT. A name
# without "::N::" does not say the arguments, so the result lines add them.
# Arguments: $1 fn_name, $@ test arguments
function bashunit::runner::apply_interpolated_title() {
  local fn_name=$1
  shift
  bashunit::state::set_test_row "$@"

  # Only "::N::"-style names interpolate; skip the capture fork for the rest.
  case "$fn_name" in
  *::*) ;;
  *)
    bashunit::state::reset_current_test_interpolated_function_name
    _BASHUNIT_RUNNER_INTERP_OUT=$fn_name
    return
    ;;
  esac

  local interpolated
  interpolated="$(bashunit::helper::interpolate_function_name "$fn_name" "$@")"
  if [ "$interpolated" != "$fn_name" ]; then
    bashunit::state::set_current_test_interpolated_function_name "$interpolated"
    bashunit::state::set_test_row
  else
    bashunit::state::reset_current_test_interpolated_function_name
  fi
  _BASHUNIT_RUNNER_INTERP_OUT=$interpolated
}

# Per-test duration is consumed by --profile, --verbose, report files, and the
# execution-time display. When none are active we can skip the clock reads,
# which matters when the clock forks an interpreter.
function bashunit::runner::needs_test_duration() {
  bashunit::env::is_profile_enabled && return 0
  bashunit::env::is_verbose_enabled && return 0
  bashunit::reports::needs_durations && return 0
  bashunit::env::is_show_execution_time_enabled && return 0
  return 1
}
