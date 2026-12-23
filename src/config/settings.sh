#!/usr/bin/env bash

# shellcheck disable=SC2034

function bashunit::env::is_parallel_run_enabled() {
  [ "$BASHUNIT_PARALLEL_RUN" = "true" ]
}

##
# Whether a per-test timeout is configured (a positive integer number of seconds).
# Returns: 0 when enabled, 1 otherwise.
##
function bashunit::env::is_test_timeout_enabled() {
  case "${BASHUNIT_TEST_TIMEOUT:-0}" in
  '' | *[!0-9]*) return 1 ;;
  esac
  [ "${BASHUNIT_TEST_TIMEOUT:-0}" -gt 0 ]
}

##
# Prints the configured per-test timeout in seconds (0 when disabled).
##
function bashunit::env::test_timeout_secs() {
  printf '%s' "${BASHUNIT_TEST_TIMEOUT:-0}"
}

##
# Prints the number of extra attempts for a failed test (0 = no retry).
# A non-numeric value is treated as 0.
##
# Validates BASHUNIT_RETRY into the integer global _BASHUNIT_RETRY_VALIDATED.
# In-shell (no fork) so the per-test hot path can read the global instead of
# capturing retry_count in a $(...) subshell every test.
_BASHUNIT_RETRY_VALIDATED=0
_BASHUNIT_REPEAT_VALIDATED=1
##
# Writes the validated repeat count into _BASHUNIT_REPEAT_VALIDATED. Mirrors
# resolve_retry_count: fork-free, and a value the validator would have rejected
# degrades to 1 rather than reaching the arithmetic in run_test.
##
function bashunit::env::resolve_repeat_count() {
  case "${BASHUNIT_REPEAT:-1}" in
  '' | *[!0-9]* | 0) _BASHUNIT_REPEAT_VALIDATED=1 ;;
  *) _BASHUNIT_REPEAT_VALIDATED="${BASHUNIT_REPEAT:-1}" ;;
  esac
}

function bashunit::env::resolve_retry_count() {
  case "${BASHUNIT_RETRY:-0}" in
  '' | *[!0-9]*) _BASHUNIT_RETRY_VALIDATED=0 ;;
  *) _BASHUNIT_RETRY_VALIDATED="${BASHUNIT_RETRY:-0}" ;;
  esac
}

function bashunit::env::retry_count() {
  bashunit::env::resolve_retry_count
  printf '%s' "$_BASHUNIT_RETRY_VALIDATED"
}

##
# --random-order and `--order-by random` are the same mode under two names, and
# either may arrive through the environment rather than the parser, so the
# predicate accepts both rather than one arm normalising into the other.
##
function bashunit::env::is_random_order_enabled() {
  [ "$BASHUNIT_RANDOM_ORDER" = "true" ] || [ "${BASHUNIT_ORDER_BY:-defined}" = "random" ]
}

function bashunit::env::is_defects_order_enabled() {
  [ "${BASHUNIT_ORDER_BY:-defined}" = "defects" ]
}

##
# Prints the configured random-order seed (empty when none set yet).
##
function bashunit::env::seed() {
  printf '%s' "${BASHUNIT_SEED:-}"
}

function bashunit::env::is_shard_enabled() {
  [ -n "${BASHUNIT_SHARD_INDEX:-}" ] && [ -n "${BASHUNIT_SHARD_TOTAL:-}" ]
}

function bashunit::env::is_changed_enabled() {
  [ "${BASHUNIT_CHANGED:-false}" = "true" ]
}

function bashunit::env::shard_index() {
  printf '%s' "${BASHUNIT_SHARD_INDEX:-}"
}

function bashunit::env::shard_total() {
  printf '%s' "${BASHUNIT_SHARD_TOTAL:-}"
}

function bashunit::env::is_show_header_enabled() {
  [ "$BASHUNIT_SHOW_HEADER" = "true" ]
}

function bashunit::env::is_header_ascii_art_enabled() {
  [ "$BASHUNIT_HEADER_ASCII_ART" = "true" ]
}

function bashunit::env::is_simple_output_enabled() {
  [ "$BASHUNIT_SIMPLE_OUTPUT" = "true" ]
}

function bashunit::env::is_stop_on_failure_enabled() {
  [ "$BASHUNIT_STOP_ON_FAILURE" = "true" ]
}

# An empty selection is a failure by default -- selecting nothing is usually a
# typo -- but a sharded CI matrix has shards with no tests in them on purpose.
# jest and vitest both spell the opt-out --passWithNoTests; this is that flag,
# kebab-cased. It never excuses a path that is not on disk: that is a wrong
# invocation, refused by name before discovery runs.
function bashunit::env::is_pass_with_no_tests_enabled() {
  [ "$BASHUNIT_PASS_WITH_NO_TESTS" = "true" ]
}

function bashunit::env::is_show_execution_time_enabled() {
  case "$BASHUNIT_SHOW_EXECUTION_TIME" in
  true) return 0 ;;
  auto) ! bashunit::clock::is_expensive ;;
  *) return 1 ;;
  esac
}

# The total "Time taken" footer costs two clock reads per run (negligible), so it
# stays visible in "auto" mode even when per-test timing is skipped; only an
# explicit "false" hides it.
function bashunit::env::is_total_execution_time_enabled() {
  [ "$BASHUNIT_SHOW_EXECUTION_TIME" != "false" ]
}

function bashunit::env::is_dev_mode_enabled() {
  [ -n "$BASHUNIT_DEV_LOG" ]
}

function bashunit::env::is_internal_log_enabled() {
  [ "$BASHUNIT_INTERNAL_LOG" = "true" ]
}

##
# Dev-log writers.
#
# They live next to BASHUNIT_DEV_LOG/BASHUNIT_INTERNAL_LOG and their predicates
# rather than in globals.sh: config/ is the lowest layer and scratch.sh logs from
# its source-time code, so keeping the writers here removes a config <-> globals.sh
# call cycle instead of papering over it with a duplicated predicate.
##
function bashunit::current_timestamp() {
  date +"%Y-%m-%d %H:%M:%S"
}

# shellcheck disable=SC2145
function bashunit::log() {
  if ! bashunit::env::is_dev_mode_enabled; then
    return
  fi

  local level="$1"
  shift

  case "$level" in
  info | INFO) level="INFO" ;;
  debug | DEBUG) level="DEBUG" ;;
  warning | WARNING) level="WARNING" ;;
  critical | CRITICAL) level="CRITICAL" ;;
  error | ERROR) level="ERROR" ;;
  *)
    set -- "$level $@"
    level="INFO"
    ;;
  esac

  echo "$(bashunit::current_timestamp) [$level]: $* #${BASH_SOURCE[1]}:${BASH_LINENO[0]}" >>"$BASHUNIT_DEV_LOG"
}

function bashunit::internal_log() {
  if ! bashunit::env::is_dev_mode_enabled || ! bashunit::env::is_internal_log_enabled; then
    return
  fi

  echo "$(bashunit::current_timestamp) [INTERNAL]: $* #${BASH_SOURCE[1]}:${BASH_LINENO[0]}" >>"$BASHUNIT_DEV_LOG"
}

function bashunit::env::is_verbose_enabled() {
  [ "$BASHUNIT_VERBOSE" = "true" ] && ! bashunit::env::is_machine_output_enabled
}

function bashunit::env::is_bench_mode_enabled() {
  [ "$BASHUNIT_BENCH_MODE" = "true" ]
}

function bashunit::env::is_no_output_enabled() {
  [ "$BASHUNIT_NO_OUTPUT" = "true" ]
}

function bashunit::env::is_show_skipped_enabled() {
  [ "$BASHUNIT_SHOW_SKIPPED" = "true" ]
}

function bashunit::env::is_show_incomplete_enabled() {
  [ "$BASHUNIT_SHOW_INCOMPLETE" = "true" ]
}

function bashunit::env::is_strict_mode_enabled() {
  [ "$BASHUNIT_STRICT_MODE" = "true" ]
}

function bashunit::env::is_stop_on_assertion_failure_enabled() {
  [ "$BASHUNIT_STOP_ON_ASSERTION_FAILURE" = "true" ]
}

function bashunit::env::is_skip_env_file_enabled() {
  [ "$BASHUNIT_SKIP_ENV_FILE" = "true" ]
}

function bashunit::env::is_login_shell_enabled() {
  [ "$BASHUNIT_LOGIN_SHELL" = "true" ]
}

function bashunit::env::is_failures_only_enabled() {
  [ "$BASHUNIT_FAILURES_ONLY" = "true" ]
}

function bashunit::env::is_show_output_on_failure_enabled() {
  [ "$BASHUNIT_SHOW_OUTPUT_ON_FAILURE" = "true" ]
}

function bashunit::env::is_no_progress_enabled() {
  [ "$BASHUNIT_NO_PROGRESS" = "true" ]
}

function bashunit::env::is_no_color_enabled() {
  [ "$BASHUNIT_NO_COLOR" = "true" ]
}

function bashunit::env::is_diff_enabled() {
  # :- guard: a user (or test) may have unset BASHUNIT_NO_DIFF; a bare read
  # dies under set -u (--strict)
  [ "${BASHUNIT_NO_DIFF:-}" != "true" ]
}

##
# Whether the current terminal can render ANSI color sequences.
# Returns 1 when TERM=dumb or when `tput colors` reports fewer than 8.
# Returns 0 when tput is missing (assume colors work, preserving prior behavior).
##
function bashunit::env::supports_color() {
  if [ "${TERM:-}" = "dumb" ]; then
    return 1
  fi

  if ! bashunit::dependencies::has_tput; then
    return 0
  fi

  local n
  n=$(tput colors 2>/dev/null)
  case "$n" in
  '' | *[!0-9]*)
    return 0
    ;;
  *)
    [ "$n" -ge 8 ]
    ;;
  esac
}

function bashunit::env::is_coverage_enabled() {
  [ "$BASHUNIT_COVERAGE" = "true" ]
}

function bashunit::env::is_tap_output_enabled() {
  [ "$BASHUNIT_OUTPUT_FORMAT" = "tap" ]
}

# Whether a test prints its TAP lines as soon as it ends. In a parallel run, the workers
# cannot know its number, so there is a report at the end, as for the other formats.
function bashunit::env::is_tap_stream_enabled() {
  bashunit::env::is_tap_output_enabled && ! bashunit::parallel::is_enabled
}

function bashunit::env::is_json_output_enabled() {
  [ "$BASHUNIT_OUTPUT_FORMAT" = "json" ]
}

function bashunit::env::is_junit_output_enabled() {
  [ "$BASHUNIT_OUTPUT_FORMAT" = "junit" ]
}

##
# Whether stdout belongs to a machine format. Every human rendering — header,
# progress, summary, coverage table, profile — is suppressed for these so the
# stream stays parseable; diagnostics still go to stderr.
#
# The formats are listed rather than tested as "not text", so a value that
# somehow bypassed validation renders the console instead of silently emitting
# nothing at all.
##
function bashunit::env::is_machine_output_enabled() {
  case "$BASHUNIT_OUTPUT_FORMAT" in
  tap | json | junit) return 0 ;;
  esac
  return 1
}

function bashunit::env::is_snapshot_prune_enabled() {
  [ "${BASHUNIT_SNAPSHOT_PRUNE:-false}" = "true" ]
}

function bashunit::env::is_snapshot_report_unused_enabled() {
  [ "$BASHUNIT_SNAPSHOT_REPORT_UNUSED" = "true" ]
}

function bashunit::env::is_snapshot_create_enabled() {
  [ "$BASHUNIT_SNAPSHOT_CREATE" = "true" ]
}

function bashunit::env::is_snapshot_update_enabled() {
  [ "$BASHUNIT_SNAPSHOT_UPDATE" = "true" ]
}

function bashunit::env::is_list_enabled() {
  [ "$BASHUNIT_LIST_TESTS" = "true" ]
}

function bashunit::env::is_list_tags_enabled() {
  [ "$BASHUNIT_LIST_TAGS" = "true" ]
}

function bashunit::env::is_fail_on_risky_enabled() {
  [ "$BASHUNIT_FAIL_ON_RISKY" = "true" ]
}

##
# Whether a test may only reach commands it mocked or the run allowed.
##
function bashunit::env::is_sandbox_enabled() {
  [ "${BASHUNIT_SANDBOX:-false}" = "true" ]
}

##
# Whether workflow-command annotations go to stdout. GitHub parses them from the
# job log, so stdout is the only sink that reaches a pull request.
#
# `auto` stays quiet outside GitHub Actions, and quiet under a machine --output
# format, whose stdout an annotation line would corrupt.
##
function bashunit::env::should_print_gha_annotations() {
  case "${BASHUNIT_GHA_ANNOTATIONS:-auto}" in
  never) return 1 ;;
  always) return 0 ;;
  esac

  [ "${_BASHUNIT_IS_OUTERMOST_RUN:-true}" = true ] &&
    [ "${GITHUB_ACTIONS:-}" = "true" ] &&
    ! bashunit::env::is_machine_output_enabled
}

##
# Whether the Markdown summary is appended to the job's step summary. Same
# outermost-run posture as the annotations: GITHUB_STEP_SUMMARY is inherited by
# every child, so a nested run would append its own fixtures' results to the
# parent's job page.
##
function bashunit::env::should_append_step_summary() {
  [ -n "${GITHUB_STEP_SUMMARY:-}" ] || return 1

  [ "${_BASHUNIT_IS_OUTERMOST_RUN:-true}" = true ]
}

function bashunit::env::is_fail_on_flaky_enabled() {
  [ "${BASHUNIT_FAIL_ON_FLAKY:-false}" = "true" ]
}

function bashunit::env::is_profile_enabled() {
  [ "$BASHUNIT_PROFILE" = "true" ]
}

function bashunit::env::active_internet_connection() {
  if [ "${BASHUNIT_NO_NETWORK:-}" = "true" ]; then
    return 1
  fi

  if command -v curl >/dev/null 2>&1; then
    curl -sfI https://github.com >/dev/null 2>&1 && return 0
  elif command -v wget >/dev/null 2>&1; then
    wget -q --spider https://github.com && return 0
  fi

  if ping -c 1 -W 3 google.com &>/dev/null; then
    return 0
  fi

  return 1
}

function bashunit::env::find_terminal_width() {
  local cols=""

  if command -v tput >/dev/null; then
    cols=$(tput cols 2>/dev/null)
  fi

  if [ -z "$cols" ] && command -v stty >/dev/null; then
    cols=$(stty size 2>/dev/null | cut -d' ' -f2)
  fi

  # Directly echo the value with fallback
  echo "${cols:-100}"
}

function bashunit::env::print_verbose() {
  bashunit::internal_log "Printing verbose environment variables"
  local IFS=$' \t\n'
  # Bash 3.0 compatible: separate declaration and assignment for arrays
  local keys
  keys=(
    "BASHUNIT_DEFAULT_PATH"
    "BASHUNIT_DEV_LOG"
    "BASHUNIT_BOOTSTRAP"
    "BASHUNIT_BOOTSTRAP_ARGS"
    "BASHUNIT_LOG_JUNIT"
    "BASHUNIT_LOG_GHA"
    "BASHUNIT_REPORT_HTML"
    "BASHUNIT_REPORT_TAP"
    "BASHUNIT_PARALLEL_RUN"
    "BASHUNIT_SHOW_HEADER"
    "BASHUNIT_HEADER_ASCII_ART"
    "BASHUNIT_SIMPLE_OUTPUT"
    "BASHUNIT_STOP_ON_FAILURE"
    "BASHUNIT_PASS_WITH_NO_TESTS"
    "BASHUNIT_SHOW_EXECUTION_TIME"
    "BASHUNIT_VERBOSE"
    "BASHUNIT_STRICT_MODE"
    "BASHUNIT_STOP_ON_ASSERTION_FAILURE"
    "BASHUNIT_SKIP_ENV_FILE"
    "BASHUNIT_LOGIN_SHELL"
    "BASHUNIT_COVERAGE"
    "BASHUNIT_COVERAGE_PATHS"
    "BASHUNIT_COVERAGE_EXCLUDE"
    "BASHUNIT_COVERAGE_REPORT"
    "BASHUNIT_COVERAGE_REPORT_HTML"
    "BASHUNIT_COVERAGE_MIN"
    "BASHUNIT_COVERAGE_ENGINE"
  )

  local max_length=0

  local key
  for key in "${keys[@]+"${keys[@]}"}"; do
    if ((${#key} > max_length)); then
      max_length=${#key}
    fi
  done

  for key in "${keys[@]+"${keys[@]}"}"; do
    bashunit::internal_log "$key=${!key}"
    printf "%s:%*s%s\n" "$key" $((max_length - ${#key} + 1)) "" "${!key}"
  done
}

EXIT_CODE_STOP_ON_FAILURE=4
