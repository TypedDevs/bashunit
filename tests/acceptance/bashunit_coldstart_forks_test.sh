#!/usr/bin/env bash
set -euo pipefail

# A start creates one folder with mktemp and derives the names of its scratch files
# from it. The acceptance tests start bashunit hundreds of times, so each process counts.
function test_coldstart_does_not_fork_mktemp_per_scratch_file() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "process tracing is unreliable under Git Bash" && return
  fi

  local trace
  trace="$(PS4='+ ' bash -x ./bashunit --version 2>&1 >/dev/null)"

  # Only runs of the program: an absolute path that ends in `mktemp`, without arguments.
  # `command -v mktemp` and `MKTEMP=` do not match.
  local mktemp_forks
  mktemp_forks="$(printf '%s\n' "$trace" | grep -cE '^\++ +/[^ ]*mktemp$' || true)"

  assert_less_than 1 "$mktemp_forks"
}

# A clock such as perl is tried by reading the time, and the first real read takes that
# value. So choosing it costs at most one process, and none where Bash or `date` is the clock.
function test_coldstart_selects_clock_impl_without_a_probe_fork() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "process tracing is unreliable under Git Bash" && return
  fi

  local trace
  trace="$(PS4='+ ' bash -x ./bashunit --version 2>&1 >/dev/null)"

  # `command -v perl` is a builtin and does not show up as a command line.
  local interp_forks
  interp_forks="$(printf '%s\n' "$trace" | grep -cE '^\++ +(perl|python|node) ' || true)"

  assert_less_or_equal_than 1 "$interp_forks"
}

# The option -w of base64 is found with a `case` over its help text.
function test_coldstart_does_not_fork_grep_to_detect_base64_wrap() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "process tracing is unreliable under Git Bash" && return
  fi

  local trace
  trace="$(PS4='+ ' bash -x ./bashunit --version 2>&1 >/dev/null)"

  # With an absolute path, so `command -v grep` does not match.
  local grep_forks
  grep_forks="$(printf '%s\n' "$trace" | grep -cE '^\++ +/[^ ]*grep ' || true)"

  assert_equals 0 "$grep_forks"
}

# One `mkdir -p` for both scratch folders.
function test_coldstart_creates_scratch_dirs_with_one_mkdir() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "process tracing is unreliable under Git Bash" && return
  fi

  local trace
  trace="$(PS4='+ ' bash -x ./bashunit --version 2>&1 >/dev/null)"

  local mkdir_forks
  mkdir_forks="$(printf '%s\n' "$trace" | grep -cE '^\++ +/?[a-z/]*mkdir ' || true)"

  assert_less_or_equal_than 1 "$mkdir_forks"
}

# The palette comes from the return slot, because a `$(bashunit::sgr N)` per color would
# fork each time. A shim in PATH does not see such a subshell: it starts no program.
function test_coldstart_does_not_fork_a_subshell_per_color() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "process tracing is unreliable under Git Bash" && return
  fi

  local trace
  trace="$(PS4='+ ' bash -x ./bashunit --version 2>&1 >/dev/null)"

  # The capturing spelling is the only caller of the echoing `bashunit::sgr`;
  # the slot writer is a different name, so it is not counted here.
  local sgr_forks
  sgr_forks="$(printf '%s\n' "$trace" | grep -cE '^\++ +bashunit::sgr( |$)' || true)"

  assert_equals 0 "$sgr_forks"
}
