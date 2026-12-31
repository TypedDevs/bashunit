#!/usr/bin/env bash

# shellcheck disable=SC2034

# Keep the scratch base per user, so another account cannot own the shared
# directory or redirect this user's files. TMPDIR can be shared as well, and
# older versions leave a "bashunit" there that the umask may have opened to others.
function bashunit::env::default_temp_root() {
  _BASHUNIT_ENV_TEMP_ROOT_OUT=${TMPDIR:-/tmp}
  # On macOS it ends with a slash.
  _BASHUNIT_ENV_TEMP_ROOT_OUT="${_BASHUNIT_ENV_TEMP_ROOT_OUT%/}/bashunit-$EUID"
  # A hook can change the folder, and a relative path would lead elsewhere then.
  case "$_BASHUNIT_ENV_TEMP_ROOT_OUT" in
  /* | [A-Za-z]:*) ;;
  *) _BASHUNIT_ENV_TEMP_ROOT_OUT="$PWD/$_BASHUNIT_ENV_TEMP_ROOT_OUT" ;;
  esac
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

# Without this check, the first of them that is missing ends bashunit without a word.
function bashunit::env::require_programs() {
  local name missing=""
  for name in cat grep mktemp awk; do
    builtin type -P "$name" >/dev/null || missing="$missing $name"
  done
  builtin type -P base64 >/dev/null || builtin type -P openssl >/dev/null || missing="$missing base64"
  [ -n "$missing" ] || return 0
  printf 'bashunit: cannot find these programs in PATH:%s\n' "$missing" >&2
  return 1
}

bashunit::env::require_programs || exit 1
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
_BASHUNIT_PS="$(type -P ps || true)"
_BASHUNIT_SLEEP="$(type -P sleep || true)"
# Derive scratch files from one run-unique directory to avoid mktemp per file.
# Consumers append lazily or guard reads with -s. The fork-free random suffix
# separates recursive and parallel invocations, like TEMP_DIR_PARALLEL_TEST_SUITE.
_BASHUNIT_RUN_OUTPUT_DIR="$_BASHUNIT_TEMP_ROOT/bashunit/run/${_BASHUNIT_OS:-Unknown}/$(bashunit::random_str 8)"
# Set once if the directory above is found missing during a run, so the warning
# is printed a single time rather than per file.
_BASHUNIT_RUN_DIR_VANISHED=false
FAILURES_OUTPUT_PATH="$_BASHUNIT_RUN_OUTPUT_DIR/failures"
SKIPPED_OUTPUT_PATH="$_BASHUNIT_RUN_OUTPUT_DIR/skipped"
INCOMPLETE_OUTPUT_PATH="$_BASHUNIT_RUN_OUTPUT_DIR/incomplete"
RISKY_OUTPUT_PATH="$_BASHUNIT_RUN_OUTPUT_DIR/risky"
PROFILE_OUTPUT_PATH="$_BASHUNIT_RUN_OUTPUT_DIR/profile"
# Prefix for one file-per-worker capture of stderr written inside a parallel
# worker but outside a test body. An ordinal is appended per spawned worker;
# these must not live under TEMP_DIR_PARALLEL_TEST_SUITE, whose every entry is
# walked by state::aggregate_parallel_results.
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

# Temporary files and folders of the tests, and all others with a name from mktemp. The end
# of the run deletes the folder, so nothing can stay behind.
BASHUNIT_TEMP_DIR="$_BASHUNIT_TEMP_ROOT/bashunit/tmp/${_BASHUNIT_RUN_OUTPUT_DIR##*/}"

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
# Arguments: $1 run output dir, $2 temp dir
# Returns: 0 when both directories exist, 1 otherwise (message on stderr)
##
function bashunit::env::create_scratch_dirs() {
  local run_dir=$1
  local temp_dir=$2

  # `mkdir -p` may race a sibling bashunit on the shared parents, so its exit
  # code alone is not conclusive; the postcondition below is what decides. Its
  # stderr is deliberately NOT silenced, so a real failure stays visible.
  # The umask keeps them private when others can enter the root.
  (umask 077 && exec mkdir -p "$run_dir" "$temp_dir") || true

  local dir
  for dir in "$run_dir" "$temp_dir"; do
    if [ ! -d "$dir" ]; then
      printf 'bashunit: cannot create the scratch directory: %s\n' "$dir" >&2
      printf 'bashunit: set TMPDIR to a writable location and try again.\n' >&2
      return 1
    fi
  done
}

if [ ! -d "${TMPDIR:-/tmp}" ]; then
  mkdir -p "${TMPDIR:-/tmp}" || true
fi
bashunit::env::secure_temp_root "$_BASHUNIT_TEMP_ROOT" || exit 1
bashunit::env::create_scratch_dirs "$_BASHUNIT_RUN_OUTPUT_DIR" "$BASHUNIT_TEMP_DIR" || exit 1

# Restore missing scratch storage before redirecting, so redirect failures
# cannot masquerade as test-source or hook failures. Warn once per run to
# expose the missing directory. Callers use /dev/null if restoration fails.
# The common -d check starts no process on the per-test path.
# Returns 0 with storage available, 1 when it cannot be restored.
function bashunit::env::ensure_run_output_dir() {
  if [ -d "$_BASHUNIT_RUN_OUTPUT_DIR" ]; then
    return 0
  fi

  if [ "$_BASHUNIT_RUN_DIR_VANISHED" = false ]; then
    _BASHUNIT_RUN_DIR_VANISHED=true
    printf 'bashunit: the run scratch directory disappeared mid-run: %s\n' \
      "$_BASHUNIT_RUN_OUTPUT_DIR" >&2
    printf 'bashunit: recreating it; please report this with the run log (#1137).\n' >&2
  fi

  mkdir -p "$_BASHUNIT_RUN_OUTPUT_DIR" 2>/dev/null
}

# Removes this run's two scratch directories (guarded like parallel::cleanup so a
# broken variable can never turn the rm loose elsewhere). Called at the end of
# a run and on SIGINT; without it every invocation leaks them.
function bashunit::env::cleanup_run_output_dir() {
  local target="$_BASHUNIT_RUN_OUTPUT_DIR"
  # Require the full <tmp>/bashunit/run/<os>/<token> path. An empty token or
  # trailing slash must not let cleanup delete the shared per-OS parent and
  # other concurrent runs. A failed command substitution can leave the token empty.
  target="${target%/}"
  case "$target" in
  */bashunit/run/*/?*)
    # Not $BASHUNIT_TEMP_DIR, which a test file can change.
    local temp_dir="$_BASHUNIT_TEMP_ROOT/bashunit/tmp/${target##*/}"
    # The runs of a watch loop share the temporary files of the bootstrap file.
    [ "${_BASHUNIT_IN_WATCH_LOOP:-}" != true ] || temp_dir=$target
    rm -rf "$target" "$temp_dir" 2>/dev/null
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
# failure leaves.
_BASHUNIT_LOADING_BOOTSTRAP=""

# Arguments: $1 - why it did not load, if known
function bashunit::env::report_unfinished_bootstrap() {
  if [ -n "$_BASHUNIT_LOADING_BOOTSTRAP" ]; then
    bashunit::env::failures_of_file_code_to_slot
    [ -z "$_BASHUNIT_STATE_FAILURES_OUT" ] || printf '%s\n' "$_BASHUNIT_STATE_FAILURES_OUT" >&2
    printf "%sError: the bootstrap file did not load: '%s'.%s\n" \
      "${_BASHUNIT_COLOR_FAILED}" "$_BASHUNIT_LOADING_BOOTSTRAP" \
      "${_BASHUNIT_COLOR_DEFAULT}" >&2
    printf "%s\n" "${1:-It ended the shell before any test ran (a syntax error, or an 'exit').}" >&2
    _BASHUNIT_LOADING_BOOTSTRAP=""
    # `bashunit watch` waits until somebody has repaired it.
    [ "${_BASHUNIT_WATCH_CALLER:-}" != "$PPID" ] || exit 0
    exit 1
  fi
}

# Call before a bootstrap file runs.
# Arguments: $1 - the file
function bashunit::env::enter_bootstrap() {
  _BASHUNIT_LOADING_BOOTSTRAP=$1
  _BASHUNIT_STATE_OUTPUT=bootstrap _BASHUNIT_TEST_OUTPUT=""
  local file=$_BASHUNIT_RUN_OUTPUT_DIR/bootstrap.subshells
  if [ -s "$file" ]; then : >"$file"; fi
  bashunit::state::expect_subshells "$file"
}

# Ends the run when an assertion of the bootstrap file failed.
function bashunit::env::finish_bootstrap() {
  bashunit::state::collect_from_subshells
  if [ "$_BASHUNIT_ASSERTIONS_FAILED" -gt 0 ]; then
    bashunit::env::report_unfinished_bootstrap "An assertion in it failed."
  fi
  _BASHUNIT_LOADING_BOOTSTRAP="" _BASHUNIT_STATE_OUTPUT="" _BASHUNIT_STATE_SUBSHELL_FILE=""
}

# Writes the text of the failed assertions into _BASHUNIT_STATE_FAILURES_OUT.
function bashunit::env::failures_of_file_code_to_slot() {
  bashunit::state::collect_from_subshells
  bashunit::state::failures_to_slot "$_BASHUNIT_TEST_OUTPUT"
}

# What this shell is running of a test file: its top level, or a file hook. An
# `exit` there, or in a script it sources, ends the whole run and leaves this
# set, which is the only trace. Empty the rest of the time.
_BASHUNIT_ENV_FILE_CODE=""
_BASHUNIT_ENV_FILE_CODE_FILE=""
_BASHUNIT_ENV_FILE_CODE_OUTPUT=""
_BASHUNIT_ENV_FILE_CODE_STDOUT=""
_BASHUNIT_ENV_FILE_CODE_STDERR=""
_BASHUNIT_ENV_FILE_CODE_OUTPUT_OUT=""
_BASHUNIT_ENV_FILE_CODE_FAILED_BEFORE=0

# The `[` for descriptors, such as "-e /dev/fd/10". On macOS, the system does not find an open
# one now and then while other processes look for theirs: with 16 of them, in four of ten
# tries. So a "no" only counts after many.
function bashunit::env::test_fd() {
  local left
  for ((left = 40; left > 0; left--)); do
    [ "$@" ] && return 0
  done
  return 1
}

_BASHUNIT_ENV_FREE_FD_OUT=""

# First descriptor from $1 up that this shell has not opened.
function bashunit::env::find_free_fd() {
  local fd=$1
  while [ "$fd" -lt 64 ] && bashunit::env::test_fd -e "/dev/fd/$fd"; do
    fd=$((fd + 1))
  done
  _BASHUNIT_ENV_FREE_FD_OUT=$fd
}

##
# Call before running test file code whose output goes to a file.
#
# An exit handler runs with that redirect still in place, so note where the real
# streams are: Bash moves each one to the first free descriptor from 10 up, and
# closes it on exec. A copy made here would stay open in a server the code
# starts, and whoever reads our output would wait for that server.
# Arguments: $1 - what is about to happen, to read before the file's name,
#            $2 - the test file, $3 - the file taking the output,
#            $4 - where stdout goes: "all" for the same file, "files" for one of
#                 its own, "stdout" or "stderr" for that stream of the run, both with
#                 ">&2" as the first redirect
##
function bashunit::env::enter_file_code() {
  bashunit::env::find_free_fd 3
  local file_fd=$_BASHUNIT_ENV_FREE_FD_OUT
  bashunit::env::find_free_fd 10
  local first=$_BASHUNIT_ENV_FREE_FD_OUT
  bashunit::env::find_free_fd $((first + 1))
  local second=$_BASHUNIT_ENV_FREE_FD_OUT

  # Bash opens the file on the first free descriptor from 3. With 3 to 9 taken,
  # that is $first, which is free again once the first stream has moved.
  if [ "$file_fd" -ge 10 ] && { [ "$4" = stdout ] || [ "$4" = stderr ]; }; then
    # ">&2" has moved stdout to $first already, so the file is on $second.
    bashunit::env::find_free_fd $((second + 1))
    second=$_BASHUNIT_ENV_FREE_FD_OUT
  elif [ "$file_fd" -ge 10 ]; then
    local swap=$first
    first=$second
    second=$swap
    # The second file takes the descriptor that the first one has left.
    if [ "$4" = files ]; then
      bashunit::env::find_free_fd $((first + 1))
      second=$_BASHUNIT_ENV_FREE_FD_OUT
    fi
  fi
  _BASHUNIT_ENV_FILE_CODE_STDOUT=$first
  _BASHUNIT_ENV_FILE_CODE_STDERR=$second
  _BASHUNIT_ENV_FILE_CODE_FILE=$2
  _BASHUNIT_ENV_FILE_CODE_OUTPUT=$3
  _BASHUNIT_ENV_FILE_CODE=$1
  _BASHUNIT_STATE_OUTPUT=$3
  case "$4" in
  stdout) _BASHUNIT_STATE_STDOUT=/dev/fd/$first ;;
  stderr) _BASHUNIT_STATE_STDOUT=/dev/fd/$second ;;
  files) _BASHUNIT_STATE_STDOUT=$_BASHUNIT_RUNNER_SOURCE_OUT_FILE_OUT ;;
  *) _BASHUNIT_STATE_STDOUT="" ;;
  esac
  bashunit::state::set_test_row

  _BASHUNIT_ENV_FILE_CODE_FAILED_BEFORE=$_BASHUNIT_ASSERTIONS_FAILED
  # The code of an earlier file can have had the same name for its output.
  if [ -s "$3.subshells" ]; then : >"$3.subshells"; fi
  bashunit::state::expect_subshells "$3.subshells"
  # A failed assertion in the code of an earlier file would skip the ones in this.
  _BASHUNIT_ASSERTION_FAILED_IN_TEST=0
  _BASHUNIT_TEST_OUTPUT=""
}

# An assertion records its failure and returns, so the status of the code that
# just ran does not show it.
function bashunit::env::file_code_failed_an_assertion() {
  bashunit::state::collect_from_subshells
  [ "$_BASHUNIT_ASSERTIONS_FAILED" -gt "$_BASHUNIT_ENV_FILE_CODE_FAILED_BEFORE" ]
}

function bashunit::env::leave_file_code() {
  _BASHUNIT_ENV_FILE_CODE=""
  _BASHUNIT_STATE_OUTPUT="" _BASHUNIT_STATE_STDOUT=""
}

##
# For exit handlers: returns 1 when no test file code ended this shell. When some
# did, points stdout and stderr back at the real ones, puts what the code printed
# in _BASHUNIT_ENV_FILE_CODE_OUTPUT_OUT and returns 0.
##
function bashunit::env::recover_from_file_code() {
  [ -n "$_BASHUNIT_ENV_FILE_CODE" ] || return 1

  # The code may have left strict options or an ERR trap behind.
  set +Eeu
  trap - ERR
  local stdout=$_BASHUNIT_ENV_FILE_CODE_STDOUT stderr=$_BASHUNIT_ENV_FILE_CODE_STDERR
  if bashunit::env::test_fd -e "/dev/fd/$stdout"; then
    exec >&"$stdout"
  fi
  if bashunit::env::test_fd -e "/dev/fd/$stderr"; then
    exec 2>&"$stderr"
  fi

  # Read it all before anything is printed: where a stream could not be pointed
  # back, it still leads to this same file.
  _BASHUNIT_ENV_FILE_CODE_OUTPUT_OUT=$("$CAT" "$_BASHUNIT_ENV_FILE_CODE_OUTPUT" 2>/dev/null) || true
  if [ "$_BASHUNIT_ENV_FILE_CODE" = loading ]; then
    bashunit::env::failures_of_file_code_to_slot
    local output=$_BASHUNIT_ENV_FILE_CODE_OUTPUT_OUT failures=$_BASHUNIT_STATE_FAILURES_OUT
    [ -z "$failures" ] || _BASHUNIT_ENV_FILE_CODE_OUTPUT_OUT=${output:+$output$'\n'}$failures
  fi
}

# Whether the handler of a signal is ending this run.
_BASHUNIT_RUN_INTERRUPTED=false
_BASHUNIT_ENV_EXIT_DEPTH=0

# Runs "$@" for an EXIT trap, but only in the shell that called own_exit_trap. Bash
# 5.2 and newer run the trap in a child as well, when a signal stops the child right
# after its start. The first command of the trap always succeeds there, even `false`,
# so this has to be a `case`. Bash 3.0 does it too, for a signal that has no trap,
# but before the child has a depth of its own, so nothing tells them apart.
function bashunit::env::on_own_exit() {
  case "$BASH_SUBSHELL" in
  "$_BASHUNIT_ENV_EXIT_DEPTH") "$@" ;;
  esac
}

# On Bash 3, a trap set in `$( )` needs an `exit` there, or it runs one level lower.
function bashunit::env::own_exit_trap() {
  _BASHUNIT_ENV_EXIT_DEPTH=$BASH_SUBSHELL
}

# Arguments: $1 - the status this shell is exiting with
function bashunit::env::fail_ended_run() {
  local status=$1
  bashunit::env::recover_from_file_code || return 0
  # A file teardown that called exit is over, and no longer owed.
  _BASHUNIT_FILE_TEARDOWN_RUNNING=false
  _BASHUNIT_FILE_TEARDOWN_PENDING=""

  printf "%sError: the run stopped while %s '%s'.%s\n" "${_BASHUNIT_COLOR_FAILED}" \
    "$_BASHUNIT_ENV_FILE_CODE" "$_BASHUNIT_ENV_FILE_CODE_FILE" "${_BASHUNIT_COLOR_DEFAULT}" >&2
  if [ -n "$_BASHUNIT_ENV_FILE_CODE_OUTPUT_OUT" ]; then
    printf "%s\n" "$_BASHUNIT_ENV_FILE_CODE_OUTPUT_OUT" >&2
  fi
  if bashunit::env::is_list_enabled && [ -s "$_BASHUNIT_RUNNER_SOURCE_OUT_FILE_OUT" ]; then
    "$CAT" "$_BASHUNIT_RUNNER_SOURCE_OUT_FILE_OUT" >&2
  fi
  bashunit::env::leave_file_code

  # A signal that waited for the teardown ends the run now.
  if [ -n "$_BASHUNIT_AFTER_FILE_TEARDOWN" ]; then
    eval "$_BASHUNIT_AFTER_FILE_TEARDOWN"
  fi
  # A teardown after a signal ends here, before the handler has stopped the rest.
  if [ "$_BASHUNIT_RUN_INTERRUPTED" = true ]; then
    bashunit::runner::stop_test_processes tree "$(jobs -pr)"
    pkill -P $$
  fi
  if bashunit::parallel::is_enabled; then
    # Files already running finish first, their hooks included.
    wait
    bashunit::parallel::cleanup
  fi
  printf "%s\n" "The file, or a script it sources, called 'exit', failed under 'set -e' or has a syntax error." >&2
  printf "%s\n" "The tests after it did not run." >&2
  if [ "${_BASHUNIT_COVERAGE_ON:-0}" = 1 ]; then
    bashunit::coverage::cleanup
  fi
  bashunit::cleanup_script_temp_files
  bashunit::env::cleanup_run_output_dir
  if [ "$status" -eq 0 ]; then
    status=1
  fi
  exit "$status"
}

function bashunit::env::end_run() {
  bashunit::env::fail_ended_run "$1"
  bashunit::env::report_unfinished_bootstrap
  bashunit::env::cleanup_run_output_dir
}

bashunit::env::own_exit_trap
trap 'bashunit::env::on_own_exit bashunit::env::end_run "$?"' EXIT

if bashunit::env::is_dev_mode_enabled; then
  bashunit::internal_log "info" "Dev log enabled" "file:$BASHUNIT_DEV_LOG"
fi
