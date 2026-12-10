#!/usr/bin/env bash

# shellcheck disable=SC2034

##
# The base for every scratch path. Without TMPDIR it is per user: a single
# shared /tmp/bashunit belonged to whoever ran bashunit first, which locked
# every other account out and let its owner redirect their files (#1471).
##
function bashunit::env::default_temp_root() {
  _BASHUNIT_ENV_TEMP_ROOT_OUT="${TMPDIR:-/tmp/bashunit-${EUID:-0}}"
}

# Git Bash does not enforce Unix ownership or permissions.
function bashunit::env::secure_temp_root() {
  local root=$1
  local created=false mode=""

  if [ ! -e "$root" ] && [ ! -L "$root" ]; then
    if mkdir -m 700 "$root" 2>/dev/null; then
      created=true
    fi
    if [ ! -e "$root" ] && [ ! -L "$root" ]; then
      printf 'bashunit: cannot create the scratch directory: %s\n' "$root" >&2
      printf 'bashunit: set TMPDIR to a writable location and try again.\n' >&2
      return 1
    fi
  fi

  local unsafe_mode=false
  if ! bashunit::check_os::is_windows && [ "$created" = false ]; then
    mode="$(command ls -ld "$root" 2>/dev/null)" || mode=""
    case "$mode" in
    ?????w* | ????????w* | '') unsafe_mode=true ;;
    esac
  fi

  if [ -L "$root" ] || [ ! -d "$root" ] || [ "$unsafe_mode" = true ] ||
    { ! bashunit::check_os::is_windows && [ ! -O "$root" ]; }; then
    printf 'bashunit: refusing to use the scratch directory %s: %s\n' "$root" \
      'it must be owned by you, not linked or writable by others.' >&2
    printf 'bashunit: set TMPDIR to a writable location and try again.\n' >&2
    return 1
  fi
}

bashunit::env::default_temp_root
_BASHUNIT_TEMP_ROOT=$_BASHUNIT_ENV_TEMP_ROOT_OUT
# Use a unique directory per run to avoid conflicts when bashunit is invoked
# recursively or multiple instances are executed in parallel.
TEMP_DIR_PARALLEL_TEST_SUITE="$_BASHUNIT_TEMP_ROOT/bashunit/parallel/${_BASHUNIT_OS:-Unknown}/$(bashunit::random_str 8)"
TEMP_FILE_PARALLEL_STOP_ON_FAILURE="$TEMP_DIR_PARALLEL_TEST_SUITE/.stop-on-failure"
TERMINAL_WIDTH="$(bashunit::env::find_terminal_width)"
CAT="$(command -v cat)"
GREP="$(command -v grep)"
MKTEMP="$(command -v mktemp)"
AWK="$(command -v awk)"
_BASHUNIT_PS="$(type -P ps 2>/dev/null || true)"
_BASHUNIT_SLEEP="$(type -P sleep 2>/dev/null || true)"
# Deferred-output scratch files. Each used to be its own `mktemp` fork; at ~258
# nested cold starts in the acceptance suite that is ~1.5k forks and dominates
# cold-start cost (#798). Derive them from one run-unique directory instead:
# `bashunit::random_str` is fork-free and every consumer appends with `>>` (which
# creates the file lazily) or guards reads with `[ -s ... ]`, so the files need
# not be pre-created. The random suffix keeps the directory unique across
# recursive and parallel invocations, matching TEMP_DIR_PARALLEL_TEST_SUITE.
_BASHUNIT_RUN_OUTPUT_DIR="$_BASHUNIT_TEMP_ROOT/bashunit/run/${_BASHUNIT_OS:-Unknown}/$(bashunit::random_str 8)"
# Set once if the directory above is found missing during a run, so the warning
# is printed a single time rather than per file (#1137).
_BASHUNIT_RUN_DIR_VANISHED=false
FAILURES_OUTPUT_PATH="$_BASHUNIT_RUN_OUTPUT_DIR/failures"
SKIPPED_OUTPUT_PATH="$_BASHUNIT_RUN_OUTPUT_DIR/skipped"
INCOMPLETE_OUTPUT_PATH="$_BASHUNIT_RUN_OUTPUT_DIR/incomplete"
RISKY_OUTPUT_PATH="$_BASHUNIT_RUN_OUTPUT_DIR/risky"
PROFILE_OUTPUT_PATH="$_BASHUNIT_RUN_OUTPUT_DIR/profile"
# Prefix for one file-per-worker capture of stderr written inside a parallel
# worker but outside a test body. An ordinal is appended per spawned worker;
# these must not live under TEMP_DIR_PARALLEL_TEST_SUITE, whose every entry is
# walked by state::aggregate_parallel_results (#864).
WORKER_STDERR_OUTPUT_PREFIX="$_BASHUNIT_RUN_OUTPUT_DIR/worker-stderr"
# Collects "<test_file>:<function_name>" for every failing test in a run so the
# next --rerun-failed can replay just those. Shared across parallel subshells.
RERUN_FAILED_OUTPUT_PATH="$_BASHUNIT_RUN_OUTPUT_DIR/rerun-failed"
RERUN_RAN_OUTPUT_PATH="$_BASHUNIT_RUN_OUTPUT_DIR/rerun-ran"
# Collects every snapshot path a test resolved, so --snapshot-report-unused can
# diff it against what is on disk. Appended from the test subshells, only when
# the flag is on, so a normal run pays nothing.
SNAPSHOT_USED_OUTPUT_PATH="$_BASHUNIT_RUN_OUTPUT_DIR/snapshots-used"
REPORTS_OUTPUT_PATH="$_BASHUNIT_RUN_OUTPUT_DIR/reports"

# Shared temp directory, initialized once at startup for performance.
BASHUNIT_TEMP_DIR="$_BASHUNIT_TEMP_ROOT/bashunit/tmp"

##
# Creates both scratch directories in a single `mkdir -p` fork.
#
# This must not fail silently: every deferred-output collector (failures,
# skipped, incomplete, risky, rerun) and every `temp_file`/`temp_dir` call
# writes under these paths, and each of them appends with `>>` or guards reads
# with `[ -s ]`. Without the directories those writes are all no-ops, so a red
# suite would render as a green one — the worst possible failure mode for a
# test runner. Abort with an actionable message instead.
#
# Arguments: $1 run output dir, $2 shared temp dir
# Returns: 0 when both directories exist, 1 otherwise (message on stderr)
##
function bashunit::env::create_scratch_dirs() {
  local run_dir=$1
  local temp_dir=$2

  # `mkdir -p` may race a sibling bashunit on the shared temp dir, so its exit
  # code alone is not conclusive; the postcondition below is what decides. Its
  # stderr is deliberately NOT silenced, so a real failure stays visible.
  mkdir -p "$run_dir" "$temp_dir" || true

  local dir
  for dir in "$run_dir" "$temp_dir"; do
    if [ ! -d "$dir" ]; then
      printf 'bashunit: cannot create the scratch directory: %s\n' "$dir" >&2
      printf 'bashunit: set TMPDIR to a writable location and try again.\n' >&2
      return 1
    fi
  done
}

# A TMPDIR shared between accounts (TMPDIR=/tmp in some CI images) has the same
# problem one level down, so the bashunit directory is checked either way.
if [ -z "${TMPDIR:-}" ]; then
  bashunit::env::secure_temp_root "$_BASHUNIT_TEMP_ROOT" || exit 1
fi
bashunit::env::secure_temp_root "$_BASHUNIT_TEMP_ROOT/bashunit" || exit 1
bashunit::env::create_scratch_dirs "$_BASHUNIT_RUN_OUTPUT_DIR" "$BASHUNIT_TEMP_DIR" || exit 1

##
# Restores the run scratch directory when it vanishes mid-run.
#
# A missing directory makes a capture redirect fail, and bash reports that as
# the *command* failing: exit 1 with nothing written to the capture file. That
# read as a test file which would not source (#1137), and as a hook that failed
# (#1345). Callers fall back to /dev/null when this returns 1 -- losing one
# capture is worth far less than failing something for a reason that is not its
# own.
#
# Says so when it happens, once per run: #1137 is open precisely because a
# scratch directory goes missing on CI and nobody can say what removed it.
# Surviving it silently would keep it that way.
#
# The common case is a `[ -d ]` builtin, so callers on the per-test path pay no
# fork (.claude/rules/perf-fork-budget.md).
# Returns: 0 when the directory is there, 1 when it could not be restored
##
function bashunit::env::ensure_run_output_dir() {
  if [ -d "$_BASHUNIT_RUN_OUTPUT_DIR" ]; then
    return 0
  fi

  if [ "${_BASHUNIT_RUN_DIR_VANISHED:-false}" = false ]; then
    _BASHUNIT_RUN_DIR_VANISHED=true
    printf 'bashunit: the run scratch directory disappeared mid-run: %s\n' \
      "$_BASHUNIT_RUN_OUTPUT_DIR" >&2
    printf 'bashunit: recreating it; please report this with the run log (#1137).\n' >&2
  fi

  mkdir -p "$_BASHUNIT_RUN_OUTPUT_DIR" 2>/dev/null
}

# Removes this run's scratch directory (guarded like parallel::cleanup so a
# broken variable can never turn the rm loose elsewhere). Called at the end of
# a run and on SIGINT; without it every invocation leaks one directory.
function bashunit::env::cleanup_run_output_dir() {
  local target="$_BASHUNIT_RUN_OUTPUT_DIR"
  # The path is "<tmp>/bashunit/run/<os>/<token>". Matching only on
  # "/bashunit/run/" also accepted the per-OS parent, so a run whose token came
  # out empty -- a failed `$(...)` fork under load is the way that happens --
  # would delete every *concurrent* run's directory on the machine rather than
  # its own. Require the token, and refuse a trailing slash, which is exactly
  # what an empty token leaves behind (#1165).
  # A trailing slash is what an empty token leaves, and it would otherwise
  # satisfy the pattern below via the parent segment; drop it so such a path
  # falls through to the refusal.
  target="${target%/}"
  case "$target" in
  */bashunit/run/*/?*)
    rm -rf "$target"
    return 0
    ;;
  *)
    bashunit::internal_log "env::cleanup_run_output_dir" "refused unsafe path:$target"
    return 1
    ;;
  esac
}

# Cover early-exit paths (--version, --help, doc, init, ...). The test-run path
# replaces this trap in main.sh and calls the cleanup explicitly instead; child
# subshells never inherit EXIT traps, so a parallel worker cannot remove the
# directory mid-run.
# Set while a bootstrap file is being sourced, cleared immediately after. A
# `source` that never returns -- a syntax error while `set -e` is active, or a
# bare `exit` in the file -- leaves it set, which is the only trace such a
# failure leaves (#1179).
_BASHUNIT_LOADING_BOOTSTRAP=""

function bashunit::env::report_unfinished_bootstrap() {
  if [ -n "${_BASHUNIT_LOADING_BOOTSTRAP:-}" ]; then
    printf "%sError: the bootstrap file did not load: '%s'.%s\n" \
      "${_BASHUNIT_COLOR_FAILED}" "$_BASHUNIT_LOADING_BOOTSTRAP" \
      "${_BASHUNIT_COLOR_DEFAULT}" >&2
    printf "%s\n" "It ended the shell before any test ran (a syntax error, or an 'exit')." >&2
    _BASHUNIT_LOADING_BOOTSTRAP=""
    exit 1
  fi
}

trap 'bashunit::env::report_unfinished_bootstrap; bashunit::env::cleanup_run_output_dir' EXIT

if bashunit::env::is_dev_mode_enabled; then
  bashunit::internal_log "info" "Dev log enabled" "file:$BASHUNIT_DEV_LOG"
fi
