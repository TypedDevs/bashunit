#!/usr/bin/env bash
set -euo pipefail

# Before Bash 5.3, `cd ""` succeeds and stays where it is. Without this, a test whose temporary
# folder could not be created would run its `git init` and `git commit` in this repository.
function cd() {
  if [ "$#" -gt 0 ] && [ -z "$1" ]; then
    echo "cd: the name of the folder is empty" >&2
    return 1
  fi
  builtin cd "$@"
}

# Strips ANSI escape sequences from stdin. Shared by acceptance tests that
# compare rendered CLI output against plain-text expectations.
function strip_ansi() {
  sed -E 's/\x1B\[[0-9;]*[A-Za-z]//g'
}

TEST_ENV_FILE="tests/acceptance/fixtures/.env.default"

# Runs ./bashunit with the default acceptance env file. Every argument reaches
# the run as typed; the exit code is the run's, so callers keep `|| ec=$?`.
function run_bashunit() {
  ./bashunit --env "$TEST_ENV_FILE" "$@"
}

# Whether a test can reach GitHub. CI sets BASHUNIT_NO_NETWORK.
function has_internet_connection() {
  if [ "${BASHUNIT_NO_NETWORK:-}" = "true" ]; then
    return 1
  fi

  if command -v curl >/dev/null 2>&1; then
    curl -sfI https://github.com >/dev/null 2>&1 && return 0
  elif command -v wget >/dev/null 2>&1; then
    wget -q --spider https://github.com && return 0
  fi

  ping -c 1 -W 3 google.com &>/dev/null
}

# Makes the time that Bash wrote into CPU_SECONDS a number.
function cpu_seconds_to_number() {
  # In some languages it has a decimal comma.
  CPU_SECONDS="${CPU_SECONDS/,/.}"
  # Seen once on Ubuntu: 0.:00. The ":" is the character behind the "9", so it probably is a
  # fraction that was rounded up to the next whole second.
  case "$CPU_SECONDS" in *.:*) CPU_SECONDS=$((${CPU_SECONDS%%.*} + 1)) ;; esac
}

# Runs a command and writes the CPU seconds that it took into CPU_SECONDS. For time
# limits: in a parallel run of the whole suite, a test mostly waits for its turn, so
# the time on the clock says little about its speed.
function measure_cpu() {
  local TIMEFORMAT=%U file status=0
  file="$(bashunit::temp_file cpu_seconds)"
  { time "$@" 2>&9 9>&-; } 9>&2 2>"$file" || status=$?
  CPU_SECONDS="$(cat "$file")"
  cpu_seconds_to_number
  return "$status"
}

function mock_non_existing_fn() {
  return 127
}

function mock_false() {
  return 1
}

function mock_true() {
  return 0
}

function mock_unknown_linux_os() {
  bashunit::mock bashunit::check_os::is_linux mock_true

  bashunit::mock bashunit::check_os::is_alpine mock_false
  bashunit::mock bashunit::check_os::is_macos mock_false
  bashunit::mock bashunit::check_os::is_windows mock_false
}


function mock_alpine_os() {
  bashunit::mock bashunit::check_os::is_linux mock_true
  bashunit::mock bashunit::check_os::is_alpine mock_true

  bashunit::mock bashunit::check_os::is_macos mock_false
  bashunit::mock bashunit::check_os::is_windows mock_false
}

function mock_macos() {
  bashunit::mock bashunit::check_os::is_macos mock_true

  bashunit::mock bashunit::check_os::is_linux mock_false
  bashunit::mock bashunit::check_os::is_alpine mock_false
  bashunit::mock bashunit::check_os::is_windows mock_false
}

function mock_windows_os() {
  bashunit::mock bashunit::check_os::is_windows mock_true

  bashunit::mock bashunit::check_os::is_linux mock_false
  bashunit::mock bashunit::check_os::is_alpine mock_false
  bashunit::mock bashunit::check_os::is_macos mock_false
}

# For unit tests of coverage: turns it off and gives its settings known values.
function isolate_coverage_state() {
  _ORIG_COVERAGE_DATA_FILE="$_BASHUNIT_COVERAGE_DATA_FILE"
  _ORIG_COVERAGE_TRACKED_FILES="$_BASHUNIT_COVERAGE_TRACKED_FILES"
  _ORIG_COVERAGE_TRACKED_CACHE_FILE="$_BASHUNIT_COVERAGE_TRACKED_CACHE_FILE"
  _ORIG_COVERAGE="${BASHUNIT_COVERAGE:-}"
  _ORIG_COVERAGE_PATHS="${BASHUNIT_COVERAGE_PATHS:-}"
  _ORIG_COVERAGE_EXCLUDE="${BASHUNIT_COVERAGE_EXCLUDE:-}"
  _ORIG_COVERAGE_REPORT="${BASHUNIT_COVERAGE_REPORT:-}"
  _ORIG_COVERAGE_MIN="${BASHUNIT_COVERAGE_MIN:-}"

  _BASHUNIT_COVERAGE_DATA_FILE=""
  _BASHUNIT_COVERAGE_TRACKED_FILES=""
  _BASHUNIT_COVERAGE_TRACKED_CACHE_FILE=""
  export BASHUNIT_COVERAGE="false"
  export BASHUNIT_COVERAGE_PATHS="src/"
  export BASHUNIT_COVERAGE_EXCLUDE="tests/*,vendor/*,*_test.sh,*Test.sh"
  export BASHUNIT_COVERAGE_REPORT=""
  export BASHUNIT_COVERAGE_MIN=""
}

function restore_coverage_state() {
  if [ -n "$_BASHUNIT_COVERAGE_DATA_FILE" ] &&
    [ "$_BASHUNIT_COVERAGE_DATA_FILE" != "$_ORIG_COVERAGE_DATA_FILE" ]; then
    local coverage_dir
    coverage_dir=$(dirname "$_BASHUNIT_COVERAGE_DATA_FILE")
    rm -rf "$coverage_dir" 2>/dev/null || true
  fi

  _BASHUNIT_COVERAGE_DATA_FILE="$_ORIG_COVERAGE_DATA_FILE"
  _BASHUNIT_COVERAGE_TRACKED_FILES="$_ORIG_COVERAGE_TRACKED_FILES"
  _BASHUNIT_COVERAGE_TRACKED_CACHE_FILE="$_ORIG_COVERAGE_TRACKED_CACHE_FILE"
  if [ -n "$_ORIG_COVERAGE" ]; then
    export BASHUNIT_COVERAGE="$_ORIG_COVERAGE"
  else
    unset BASHUNIT_COVERAGE
  fi
  if [ -n "$_ORIG_COVERAGE_PATHS" ]; then
    export BASHUNIT_COVERAGE_PATHS="$_ORIG_COVERAGE_PATHS"
  else
    unset BASHUNIT_COVERAGE_PATHS
  fi
  if [ -n "$_ORIG_COVERAGE_EXCLUDE" ]; then
    export BASHUNIT_COVERAGE_EXCLUDE="$_ORIG_COVERAGE_EXCLUDE"
  else
    unset BASHUNIT_COVERAGE_EXCLUDE
  fi
  if [ -n "$_ORIG_COVERAGE_REPORT" ]; then
    export BASHUNIT_COVERAGE_REPORT="$_ORIG_COVERAGE_REPORT"
  else
    unset BASHUNIT_COVERAGE_REPORT
  fi
  if [ -n "$_ORIG_COVERAGE_MIN" ]; then
    export BASHUNIT_COVERAGE_MIN="$_ORIG_COVERAGE_MIN"
  else
    unset BASHUNIT_COVERAGE_MIN
  fi
}

# For unit tests of the reports: no rows, no report, and a file for the output of a writer.
function isolate_report_state() {
  bashunit::reports::clear_rows
  _BASHUNIT_REPORTS_CURRENT_OUTPUT=""
  _BASHUNIT_TEST_LOCATION=""

  unset BASHUNIT_LOG_JUNIT
  unset BASHUNIT_REPORT_HTML
  unset BASHUNIT_LOG_GHA
  unset BASHUNIT_REPORT_TAP

  # These are two more reasons to collect rows, and GitHub Actions switches them on.
  export BASHUNIT_GHA_ANNOTATIONS=never
  unset GITHUB_STEP_SUMMARY
  unset BASHUNIT_REPORT_MD

  _TEMP_OUTPUT_FILE=$(mktemp)
}

function restore_report_state() {
  [[ -n "$_TEMP_OUTPUT_FILE" && -f "$_TEMP_OUTPUT_FILE" ]] && rm -f "$_TEMP_OUTPUT_FILE"

  unset BASHUNIT_LOG_JUNIT
  unset BASHUNIT_REPORT_HTML
  unset BASHUNIT_LOG_GHA
  unset BASHUNIT_GHA_ANNOTATIONS
  unset BASHUNIT_REPORT_MD
}
