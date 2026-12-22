#!/usr/bin/env bash
set -euo pipefail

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

# Runs a command and writes the CPU seconds that it took into CPU_SECONDS. For time
# limits: in a parallel run of the whole suite, a test mostly waits for its turn, so
# the time on the clock says little about its speed.
function measure_cpu() {
  local TIMEFORMAT=%U file status=0
  file="$(bashunit::temp_file cpu_seconds)"
  { time "$@" 2>&9 9>&-; } 9>&2 2>"$file" || status=$?
  CPU_SECONDS="$(cat "$file")"
  # In some languages it has a decimal comma.
  CPU_SECONDS="${CPU_SECONDS/,/.}"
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

  bashunit::mock bashunit::check_os::is_ubuntu mock_false
  bashunit::mock bashunit::check_os::is_alpine mock_false
  bashunit::mock bashunit::check_os::is_busybox mock_false
  bashunit::mock bashunit::check_os::is_macos mock_false
  bashunit::mock bashunit::check_os::is_windows mock_false
}


function mock_alpine_os() {
  bashunit::mock bashunit::check_os::is_linux mock_true
  bashunit::mock bashunit::check_os::is_alpine mock_true
  bashunit::mock bashunit::check_os::is_busybox mock_true

  bashunit::mock bashunit::check_os::is_ubuntu mock_false
  bashunit::mock bashunit::check_os::is_macos mock_false
  bashunit::mock bashunit::check_os::is_windows mock_false
}

function mock_macos() {
  bashunit::mock bashunit::check_os::is_macos mock_true

  bashunit::mock bashunit::check_os::is_linux mock_false
  bashunit::mock bashunit::check_os::is_alpine mock_false
  bashunit::mock bashunit::check_os::is_ubuntu mock_false
  bashunit::mock bashunit::check_os::is_busybox mock_false
  bashunit::mock bashunit::check_os::is_windows mock_false
}

function mock_windows_os() {
  bashunit::mock bashunit::check_os::is_windows mock_true

  bashunit::mock bashunit::check_os::is_linux mock_false
  bashunit::mock bashunit::check_os::is_alpine mock_false
  bashunit::mock bashunit::check_os::is_ubuntu mock_false
  bashunit::mock bashunit::check_os::is_busybox mock_false
  bashunit::mock bashunit::check_os::is_macos mock_false
}
