#!/usr/bin/env bash
set -euo pipefail

# The docs are read in one awk pass, and not with a sed for each line.
function test_doc_command_does_not_fork_sed_per_line() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "process tracing is unreliable under Git Bash" && return
  fi

  local trace
  trace="$(PS4='+ ' bash -x ./bashunit doc equals 2>&1 >/dev/null)"

  # `sed` runs by its name here, so both forms count.
  local sed_forks
  sed_forks="$(printf '%s\n' "$trace" | grep -cE '^\++ +(/[^ ]*/)?sed ' || true)"

  assert_equals 0 "$sed_forks"
}
