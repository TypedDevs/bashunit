#!/usr/bin/env bash

# How to call this bashunit again. For a name without a slash, as in `bash bashunit`, a
# shell would look in the PATH.
case "$0" in
*/*) _BASHUNIT_COMMAND=$0 ;;
*) _BASHUNIT_COMMAND=./$0 ;;
esac

_BASHUNIT_ENV_SETTING_OUT=""

# Removes the spaces around a value, and what a shell ignores behind one in .env: a carriage
# return and a comment. Keeps the quotes.
# Arguments: $1 - the text behind the "="
function bashunit::env::trim_setting_to_slot() {
  local text=${1#"${1%%[![:space:]]*}"} quoted=""
  # A "#" right behind the "=" belongs to the value.
  case "$text" in \#*) [ "$text" = "$1" ] || text="" ;; esac
  case "$text" in
  \"*\"*) quoted=${text#\"} quoted=${quoted%%\"*} quoted=\"$quoted\" ;;
  \'*\'*) quoted=${text#\'} quoted=${quoted%%\'*} quoted=\'$quoted\' ;;
  esac
  local rest=${text#"$quoted"}
  # A "#" inside of a word does not start a comment.
  case "$rest" in *[[:space:]]\#*) rest=${rest%%[[:space:]]\#*} ;; esac
  _BASHUNIT_ENV_SETTING_OUT=$quoted${rest%"${rest##*[![:space:]]}"}
}

function bashunit::env::load_config_file() {
  local file=$1
  [ -f "$file" ] || return 0

  local line key val __bu_in_suite=false
  while IFS= read -r line || [ -n "$line" ]; do
    line=${line#"${line%%[![:space:]]*}"}
    case "$line" in
    '' | '#'*) continue ;;
    esac
    case "$line" in
    '['*)
      line=${line%"${line##*[![:space:]]}"}
      case "$line" in
      '[suite:'*']') __bu_in_suite=true; continue ;;
      '['*']') __bu_in_suite=false; continue ;;
      esac
      ;;
    esac
    if [ "$__bu_in_suite" = true ]; then
      continue
    fi
    case "$line" in export\ *) line=${line#export } ;; esac
    case "$line" in
    *=*) ;;
    *) continue ;;
    esac

    key=${line%%=*}
    val=${line#*=}

    # Only accept valid shell identifiers (defends the eval below)
    case "$key" in
    '' | *[!A-Za-z0-9_]* | [0-9]*) continue ;;
    esac

    case "$key" in BASHUNIT_*) bashunit::env::trim_setting_to_slot "$val"; val=$_BASHUNIT_ENV_SETTING_OUT ;; esac

    case "$val" in
    \"*\") val=${val#\"} val=${val%\"} ;;
    \'*\') val=${val#\'} val=${val%\'} ;;
    esac

    # Apply only when unset: env var / CLI flag > config file
    eval "export $key=\"\${$key:-\$val}\""
  done <"$file"
}

# Reports a deprecated form once per run, on stderr so it cannot corrupt a
# report on stdout. Silence with BASHUNIT_NO_DEPRECATION_WARNINGS=true.
#
# A form warns here for at least one minor release before a major one removes it.
#
# Arguments: $1 the deprecated form, $2 what to use instead
function bashunit::env::warn_deprecated() {
  [ "${BASHUNIT_NO_DEPRECATION_WARNINGS:-false}" = "true" ] && return 0

  printf "%sDeprecated: %s. Use %s instead.%s\n" \
    "${_BASHUNIT_COLOR_SKIPPED:-}" "$1" "$2" "${_BASHUNIT_COLOR_DEFAULT:-}" >&2
}

##
# Echoes $1 when it is a positive integer, otherwise echoes the default $2.
# Arguments: $1 candidate value, $2 fallback default
##
function bashunit::env::positive_int_or_default() {
  local value="$1"
  local default="$2"
  case "$value" in
  '' | *[!0-9]* | 0) echo "$default" ;;
  *) echo "$value" ;;
  esac
}

# These files come last: the environment and the options win over them.
if [ "${BASHUNIT_SKIP_ENV_FILE:-false}" != "true" ]; then
  bashunit::env::load_config_file ".bashunitrc"

  if [ -f ".env" ]; then
    # Sourcing under allexport makes empty assignments overwrite exported values.
    # Restore non-empty caller BASHUNIT_* values that the file blanked.
    # A non-empty .env entry takes precedence over the caller.
    _bashunit_env_preserved=""
    for _bashunit_env_name in $(compgen -v BASHUNIT_); do
      eval "_bashunit_env_value=\${$_bashunit_env_name}"
      if [ -n "$_bashunit_env_value" ]; then
        _bashunit_env_preserved="$_bashunit_env_preserved $_bashunit_env_name"
        eval "_bashunit_env_saved_$_bashunit_env_name=\$_bashunit_env_value"
      fi
    done

    set -o allexport
    # shellcheck source=/dev/null
    source .env
    set +o allexport

    for _bashunit_env_name in $_bashunit_env_preserved; do
      eval "_bashunit_env_value=\${$_bashunit_env_name}"
      if [ -z "$_bashunit_env_value" ]; then
        eval "export $_bashunit_env_name=\$_bashunit_env_saved_$_bashunit_env_name"
      fi
      eval "unset _bashunit_env_saved_$_bashunit_env_name"
    done

    unset _bashunit_env_preserved _bashunit_env_name _bashunit_env_value
  fi
fi

# These names also work without the prefix. Newer settings have no such name, because one like
# RETRY, SEED or CHANGED can come from another tool and change the run by mistake.
# tests/unit/config/env_deprecated_aliases_test.sh compares the list with the lines below.
_BASHUNIT_DEPRECATED_ALIASES="DEFAULT_PATH DEV_LOG BOOTSTRAP BOOTSTRAP_ARGS
LOG_JUNIT LOG_GHA REPORT_HTML REPORT_TAP REPORT_JSON WATCH_INTERVAL COVERAGE
COVERAGE_PATHS COVERAGE_EXCLUDE COVERAGE_REPORT COVERAGE_REPORT_HTML
COVERAGE_MIN COVERAGE_THRESHOLD_LOW COVERAGE_THRESHOLD_HIGH PARALLEL_RUN
SHOW_HEADER HEADER_ASCII_ART SIMPLE_OUTPUT STOP_ON_FAILURE PASS_WITH_NO_TESTS SHOW_EXECUTION_TIME
VERBOSE BENCH_MODE NO_OUTPUT INTERNAL_LOG SHOW_SKIPPED SHOW_INCOMPLETE
STRICT_MODE STOP_ON_ASSERTION_FAILURE SKIP_ENV_FILE LOGIN_SHELL FAILURES_ONLY
SHOW_OUTPUT_ON_FAILURE NO_DIFF NO_PROGRESS OUTPUT_FORMAT FAIL_ON_RISKY PROFILE
PROFILE_COUNT TEST_TIMEOUT"

# Without the prefix. tests/unit/config/settings_test.sh compares them with the defaults.
_BASHUNIT_BOOLEAN_SETTINGS="COVERAGE COVERAGE_SHOW_LINE_HITS COVERAGE_SHOW_FUNCTIONS
COVERAGE_SHOW_UNCOVERED PARALLEL_RUN SHOW_HEADER HEADER_ASCII_ART SIMPLE_OUTPUT STOP_ON_FAILURE
PASS_WITH_NO_TESTS VERBOSE BENCH_MODE NO_OUTPUT INTERNAL_LOG SHOW_SKIPPED SHOW_INCOMPLETE
STRICT_MODE STOP_ON_ASSERTION_FAILURE SKIP_ENV_FILE LOGIN_SHELL FAILURES_ONLY NO_COLOR NO_DIFF
SHOW_OUTPUT_ON_FAILURE NO_PROGRESS FAIL_ON_RISKY SNAPSHOT_PRUNE SANDBOX PROFILE RANDOM_ORDER
RERUN_FAILED FAIL_ON_FLAKY CHANGED LIST_TESTS LIST_TAGS SNAPSHOT_UPDATE SNAPSHOT_CREATE
SNAPSHOT_REPORT_UNUSED NO_DEPRECATION_WARNINGS"

# The names without the prefix that give a value. Looked up before the lines with `:=`, which
# set both names.
_bashunit_deprecated_in_use=""
# With those that a prefixed name without a value lets through.
_BASHUNIT_UNPREFIXED_IN_USE=" "
for _bashunit_alias in $_BASHUNIT_DEPRECATED_ALIASES; do
  eval "_bashunit_alias_value=\${$_bashunit_alias:-}"
  eval "_bashunit_alias_prefixed=\${BASHUNIT_$_bashunit_alias:-}"
  [ -n "$_bashunit_alias_value" ] && [ -z "$_bashunit_alias_prefixed" ] || continue
  _BASHUNIT_UNPREFIXED_IN_USE="$_BASHUNIT_UNPREFIXED_IN_USE$_bashunit_alias "
  eval "_bashunit_alias_prefixed=\${BASHUNIT_$_bashunit_alias+set}"
  [ -n "$_bashunit_alias_prefixed" ] ||
    _bashunit_deprecated_in_use="$_bashunit_deprecated_in_use $_bashunit_alias"
  # Other tools set names such as VERBOSE to 1, which must not become an error of the
  # setting with the prefix. It counts as false, as before.
  case "$_bashunit_alias_value:$_bashunit_alias" in
  true:* | false:* | auto:SHOW_EXECUTION_TIME) ;;
  *:SHOW_EXECUTION_TIME) BASHUNIT_SHOW_EXECUTION_TIME=auto ;;
  *)
    case " $_BASHUNIT_BOOLEAN_SETTINGS " in
    *[[:space:]]"$_bashunit_alias"[[:space:]]*) eval "BASHUNIT_$_bashunit_alias=false" ;;
    esac
    ;;
  esac
done
unset _bashunit_alias _bashunit_alias_prefixed _bashunit_alias_value

if [ -n "$_bashunit_deprecated_in_use" ]; then
  for _bashunit_alias in $_bashunit_deprecated_in_use; do
    bashunit::env::warn_deprecated \
      "the unprefixed \`$_bashunit_alias\`" "\`BASHUNIT_$_bashunit_alias\`"
  done
  unset _bashunit_alias
fi

_BASHUNIT_DEFAULT_DEFAULT_PATH="tests"
_BASHUNIT_DEFAULT_BOOTSTRAP="tests/bootstrap.sh"
_BASHUNIT_DEFAULT_DEV_LOG=""
_BASHUNIT_DEFAULT_LOG_JUNIT=""
_BASHUNIT_DEFAULT_LOG_GHA=""
_BASHUNIT_DEFAULT_REPORT_HTML=""
_BASHUNIT_DEFAULT_REPORT_TAP=""
_BASHUNIT_DEFAULT_REPORT_JSON=""
_BASHUNIT_DEFAULT_REPORT_MD=""

_BASHUNIT_DEFAULT_COVERAGE="false"
_BASHUNIT_DEFAULT_COVERAGE_PATHS=""
_BASHUNIT_DEFAULT_COVERAGE_EXCLUDE="tests/*,vendor/*,*_test.sh,*Test.sh"
_BASHUNIT_DEFAULT_COVERAGE_REPORT="coverage/lcov.info"
_BASHUNIT_DEFAULT_COVERAGE_REPORT_HTML=""
_BASHUNIT_DEFAULT_COVERAGE_REPORT_COBERTURA=""
_BASHUNIT_DEFAULT_COVERAGE_MIN=""
_BASHUNIT_DEFAULT_COVERAGE_THRESHOLD_LOW="50"
_BASHUNIT_DEFAULT_COVERAGE_THRESHOLD_HIGH="80"
_BASHUNIT_DEFAULT_COVERAGE_SHOW_LINE_HITS="false"
# Opt-in text-report blocks, read by src/coverage/report_text.sh
_BASHUNIT_DEFAULT_COVERAGE_SHOW_FUNCTIONS="false"
_BASHUNIT_DEFAULT_COVERAGE_SHOW_UNCOVERED="false"
# Tracing engine: auto|xtrace|trap. auto takes the xtrace fast path wherever
# BASH_XTRACEFD exists (Bash 4.1+) and the DEBUG trap below it (ADR-009)
_BASHUNIT_DEFAULT_COVERAGE_ENGINE="auto"
# Restrict the coverage text report to lines changed against this ref
_BASHUNIT_DEFAULT_COVERAGE_DIFF=""

: "${BASHUNIT_DEFAULT_PATH:=${DEFAULT_PATH:=$_BASHUNIT_DEFAULT_DEFAULT_PATH}}"
: "${BASHUNIT_DEV_LOG:=${DEV_LOG:=$_BASHUNIT_DEFAULT_DEV_LOG}}"
: "${BASHUNIT_BOOTSTRAP:=${BOOTSTRAP:=$_BASHUNIT_DEFAULT_BOOTSTRAP}}"
: "${BASHUNIT_BOOTSTRAP_ARGS:=${BOOTSTRAP_ARGS:=}}"
: "${BASHUNIT_LOG_JUNIT:=${LOG_JUNIT:=$_BASHUNIT_DEFAULT_LOG_JUNIT}}"
: "${BASHUNIT_LOG_GHA:=${LOG_GHA:=$_BASHUNIT_DEFAULT_LOG_GHA}}"
: "${BASHUNIT_REPORT_HTML:=${REPORT_HTML:=$_BASHUNIT_DEFAULT_REPORT_HTML}}"
: "${BASHUNIT_REPORT_TAP:=${REPORT_TAP:=$_BASHUNIT_DEFAULT_REPORT_TAP}}"
: "${BASHUNIT_REPORT_JSON:=${REPORT_JSON:=$_BASHUNIT_DEFAULT_REPORT_JSON}}"

# Watch mode polling interval (seconds) used by the pure-shell fallback
_BASHUNIT_DEFAULT_WATCH_INTERVAL="2"
: "${BASHUNIT_WATCH_INTERVAL:=${WATCH_INTERVAL:=$_BASHUNIT_DEFAULT_WATCH_INTERVAL}}"
BASHUNIT_WATCH_INTERVAL=$(bashunit::env::positive_int_or_default \
  "$BASHUNIT_WATCH_INTERVAL" "$_BASHUNIT_DEFAULT_WATCH_INTERVAL")

: "${BASHUNIT_COVERAGE:=${COVERAGE:=$_BASHUNIT_DEFAULT_COVERAGE}}"
: "${BASHUNIT_COVERAGE_PATHS:=${COVERAGE_PATHS:=$_BASHUNIT_DEFAULT_COVERAGE_PATHS}}"
: "${BASHUNIT_COVERAGE_EXCLUDE:=${COVERAGE_EXCLUDE:=$_BASHUNIT_DEFAULT_COVERAGE_EXCLUDE}}"
: "${BASHUNIT_COVERAGE_REPORT:=${COVERAGE_REPORT:=$_BASHUNIT_DEFAULT_COVERAGE_REPORT}}"
: "${BASHUNIT_COVERAGE_REPORT_HTML:=${COVERAGE_REPORT_HTML:=$_BASHUNIT_DEFAULT_COVERAGE_REPORT_HTML}}"
: "${BASHUNIT_COVERAGE_MIN:=${COVERAGE_MIN:=$_BASHUNIT_DEFAULT_COVERAGE_MIN}}"
: "${BASHUNIT_COVERAGE_THRESHOLD_LOW:=${COVERAGE_THRESHOLD_LOW:=$_BASHUNIT_DEFAULT_COVERAGE_THRESHOLD_LOW}}"
: "${BASHUNIT_COVERAGE_THRESHOLD_HIGH:=${COVERAGE_THRESHOLD_HIGH:=$_BASHUNIT_DEFAULT_COVERAGE_THRESHOLD_HIGH}}"
: "${BASHUNIT_COVERAGE_SHOW_LINE_HITS:=$_BASHUNIT_DEFAULT_COVERAGE_SHOW_LINE_HITS}"
: "${BASHUNIT_COVERAGE_SHOW_FUNCTIONS:=$_BASHUNIT_DEFAULT_COVERAGE_SHOW_FUNCTIONS}"
: "${BASHUNIT_COVERAGE_SHOW_UNCOVERED:=$_BASHUNIT_DEFAULT_COVERAGE_SHOW_UNCOVERED}"
: "${BASHUNIT_COVERAGE_ENGINE:=$_BASHUNIT_DEFAULT_COVERAGE_ENGINE}"
: "${BASHUNIT_COVERAGE_REPORT_COBERTURA:=$_BASHUNIT_DEFAULT_COVERAGE_REPORT_COBERTURA}"
: "${BASHUNIT_COVERAGE_DIFF:=$_BASHUNIT_DEFAULT_COVERAGE_DIFF}"

_BASHUNIT_DEFAULT_PARALLEL_RUN="false"
# Worker cap for --parallel (0 = unbounded)
_BASHUNIT_DEFAULT_PARALLEL_JOBS="0"
_BASHUNIT_DEFAULT_SHOW_HEADER="true"
_BASHUNIT_DEFAULT_HEADER_ASCII_ART="false"
_BASHUNIT_DEFAULT_SIMPLE_OUTPUT="false"
_BASHUNIT_DEFAULT_STOP_ON_FAILURE="false"
_BASHUNIT_DEFAULT_PASS_WITH_NO_TESTS="false"
# "auto" shows per-test times only when the clock is fork-free.
_BASHUNIT_DEFAULT_SHOW_EXECUTION_TIME="auto"
_BASHUNIT_DEFAULT_VERBOSE="false"
_BASHUNIT_DEFAULT_BENCH_MODE="false"
_BASHUNIT_DEFAULT_NO_OUTPUT="false"
_BASHUNIT_DEFAULT_INTERNAL_LOG="false"
_BASHUNIT_DEFAULT_SHOW_SKIPPED="false"
_BASHUNIT_DEFAULT_SHOW_INCOMPLETE="false"
_BASHUNIT_DEFAULT_STRICT_MODE="false"
_BASHUNIT_DEFAULT_STOP_ON_ASSERTION_FAILURE="true"
_BASHUNIT_DEFAULT_SKIP_ENV_FILE="false"
_BASHUNIT_DEFAULT_LOGIN_SHELL="false"
_BASHUNIT_DEFAULT_FAILURES_ONLY="false"
_BASHUNIT_DEFAULT_NO_COLOR="false"
_BASHUNIT_DEFAULT_NO_DIFF="false"
_BASHUNIT_DEFAULT_SHOW_OUTPUT_ON_FAILURE="true"
_BASHUNIT_DEFAULT_NO_PROGRESS="false"
_BASHUNIT_DEFAULT_OUTPUT_FORMAT=""
_BASHUNIT_DEFAULT_FAIL_ON_RISKY="false"
_BASHUNIT_DEFAULT_SNAPSHOT_PRUNE="false"
_BASHUNIT_DEFAULT_BENCH_BASELINE=""
_BASHUNIT_DEFAULT_BENCH_BASELINE_TOLERANCE="10"
_BASHUNIT_DEFAULT_BENCH_BASELINE_UPDATE=""
_BASHUNIT_DEFAULT_BENCH_REPORT_JSON=""
_BASHUNIT_DEFAULT_BENCH_REPORT_JUNIT=""
_BASHUNIT_DEFAULT_SANDBOX="false"
_BASHUNIT_DEFAULT_SANDBOX_ALLOW=""
_BASHUNIT_DEFAULT_PROFILE="false"
_BASHUNIT_DEFAULT_PROFILE_COUNT="10"
# Per-test timeout in seconds (0 = disabled)
_BASHUNIT_DEFAULT_TEST_TIMEOUT="0"
# Extra attempts for a failed test (0 = no retry)
_BASHUNIT_DEFAULT_RETRY="0"
_BASHUNIT_DEFAULT_RANDOM_ORDER="false"
# Seed for --random-order (empty = generate one and print it)
_BASHUNIT_DEFAULT_SEED=""
# Shard <index>/<total> (empty = disabled)
_BASHUNIT_DEFAULT_SHARD_INDEX=""
_BASHUNIT_DEFAULT_SHARD_TOTAL=""
_BASHUNIT_DEFAULT_RERUN_FAILED="false"
# When to print GitHub Actions annotations to stdout: auto|always|never
_BASHUNIT_DEFAULT_GHA_ANNOTATIONS="auto"
# Run each selected test n times; the test fails if any iteration fails
_BASHUNIT_DEFAULT_REPEAT="1"
_BASHUNIT_DEFAULT_FAIL_ON_FLAKY="false"
# Execution order: defined (definition order), defects (last run's failures
# first) or random (equivalent to --random-order)
_BASHUNIT_DEFAULT_ORDER_BY="defined"
_BASHUNIT_DEFAULT_CHANGED="false"
# The ref --changed diffs against (empty = origin/HEAD, then HEAD)
_BASHUNIT_DEFAULT_CHANGED_REF=""
# Comma-separated
_BASHUNIT_DEFAULT_EXCLUDE_FILTER=""
_BASHUNIT_DEFAULT_LIST_TESTS="false"
# Rendering for --list: text (one id per line) or json
_BASHUNIT_DEFAULT_LIST_FORMAT="text"
_BASHUNIT_DEFAULT_LIST_TAGS="false"
_BASHUNIT_DEFAULT_SNAPSHOT_UPDATE="false"
# false = a missing one fails
_BASHUNIT_DEFAULT_SNAPSHOT_CREATE="true"
_BASHUNIT_DEFAULT_SNAPSHOT_REPORT_UNUSED="false"

: "${BASHUNIT_PARALLEL_RUN:=${PARALLEL_RUN:=$_BASHUNIT_DEFAULT_PARALLEL_RUN}}"
: "${BASHUNIT_PARALLEL_JOBS:=$_BASHUNIT_DEFAULT_PARALLEL_JOBS}"
: "${BASHUNIT_SHOW_HEADER:=${SHOW_HEADER:=$_BASHUNIT_DEFAULT_SHOW_HEADER}}"
: "${BASHUNIT_HEADER_ASCII_ART:=${HEADER_ASCII_ART:=$_BASHUNIT_DEFAULT_HEADER_ASCII_ART}}"
: "${BASHUNIT_SIMPLE_OUTPUT:=${SIMPLE_OUTPUT:=$_BASHUNIT_DEFAULT_SIMPLE_OUTPUT}}"
: "${BASHUNIT_STOP_ON_FAILURE:=${STOP_ON_FAILURE:=$_BASHUNIT_DEFAULT_STOP_ON_FAILURE}}"
: "${BASHUNIT_PASS_WITH_NO_TESTS:=${PASS_WITH_NO_TESTS:=$_BASHUNIT_DEFAULT_PASS_WITH_NO_TESTS}}"
: "${BASHUNIT_SHOW_EXECUTION_TIME:=${SHOW_EXECUTION_TIME:=$_BASHUNIT_DEFAULT_SHOW_EXECUTION_TIME}}"
: "${BASHUNIT_VERBOSE:=${VERBOSE:=$_BASHUNIT_DEFAULT_VERBOSE}}"
: "${BASHUNIT_BENCH_MODE:=${BENCH_MODE:=$_BASHUNIT_DEFAULT_BENCH_MODE}}"
: "${BASHUNIT_NO_OUTPUT:=${NO_OUTPUT:=$_BASHUNIT_DEFAULT_NO_OUTPUT}}"
: "${BASHUNIT_INTERNAL_LOG:=${INTERNAL_LOG:=$_BASHUNIT_DEFAULT_INTERNAL_LOG}}"
: "${BASHUNIT_SHOW_SKIPPED:=${SHOW_SKIPPED:=$_BASHUNIT_DEFAULT_SHOW_SKIPPED}}"
: "${BASHUNIT_SHOW_INCOMPLETE:=${SHOW_INCOMPLETE:=$_BASHUNIT_DEFAULT_SHOW_INCOMPLETE}}"
: "${BASHUNIT_STRICT_MODE:=${STRICT_MODE:=$_BASHUNIT_DEFAULT_STRICT_MODE}}"
: "${BASHUNIT_STOP_ON_ASSERTION_FAILURE:=${STOP_ON_ASSERTION_FAILURE:=$_BASHUNIT_DEFAULT_STOP_ON_ASSERTION_FAILURE}}"
: "${BASHUNIT_SKIP_ENV_FILE:=${SKIP_ENV_FILE:=$_BASHUNIT_DEFAULT_SKIP_ENV_FILE}}"
: "${BASHUNIT_LOGIN_SHELL:=${LOGIN_SHELL:=$_BASHUNIT_DEFAULT_LOGIN_SHELL}}"
: "${BASHUNIT_FAILURES_ONLY:=${FAILURES_ONLY:=$_BASHUNIT_DEFAULT_FAILURES_ONLY}}"
: "${BASHUNIT_SHOW_OUTPUT_ON_FAILURE:=${SHOW_OUTPUT_ON_FAILURE:=$_BASHUNIT_DEFAULT_SHOW_OUTPUT_ON_FAILURE}}"
: "${BASHUNIT_NO_DIFF:=${NO_DIFF:=$_BASHUNIT_DEFAULT_NO_DIFF}}"
: "${BASHUNIT_NO_PROGRESS:=${NO_PROGRESS:=$_BASHUNIT_DEFAULT_NO_PROGRESS}}"
: "${BASHUNIT_OUTPUT_FORMAT:=${OUTPUT_FORMAT:=$_BASHUNIT_DEFAULT_OUTPUT_FORMAT}}"
: "${BASHUNIT_FAIL_ON_RISKY:=${FAIL_ON_RISKY:=$_BASHUNIT_DEFAULT_FAIL_ON_RISKY}}"
: "${BASHUNIT_SNAPSHOT_PRUNE:=$_BASHUNIT_DEFAULT_SNAPSHOT_PRUNE}"
: "${BASHUNIT_BENCH_BASELINE:=$_BASHUNIT_DEFAULT_BENCH_BASELINE}"
: "${BASHUNIT_BENCH_BASELINE_TOLERANCE:=$_BASHUNIT_DEFAULT_BENCH_BASELINE_TOLERANCE}"
: "${BASHUNIT_BENCH_BASELINE_UPDATE:=$_BASHUNIT_DEFAULT_BENCH_BASELINE_UPDATE}"
: "${BASHUNIT_BENCH_REPORT_JSON:=$_BASHUNIT_DEFAULT_BENCH_REPORT_JSON}"
: "${BASHUNIT_BENCH_REPORT_JUNIT:=$_BASHUNIT_DEFAULT_BENCH_REPORT_JUNIT}"
: "${BASHUNIT_SANDBOX:=$_BASHUNIT_DEFAULT_SANDBOX}"
: "${BASHUNIT_SANDBOX_ALLOW:=$_BASHUNIT_DEFAULT_SANDBOX_ALLOW}"
: "${BASHUNIT_PROFILE:=${PROFILE:=$_BASHUNIT_DEFAULT_PROFILE}}"
: "${BASHUNIT_PROFILE_COUNT:=${PROFILE_COUNT:=$_BASHUNIT_DEFAULT_PROFILE_COUNT}}"
# As for the booleans, a PROFILE_COUNT of another tool must not become an error.
case "$_BASHUNIT_UNPREFIXED_IN_USE" in
*" PROFILE_COUNT "*)
  if ! bashunit::math::count_to_slot "$BASHUNIT_PROFILE_COUNT" || [ "$_BASHUNIT_MATH_COUNT_OUT" -eq 0 ]; then
    BASHUNIT_PROFILE_COUNT=$_BASHUNIT_DEFAULT_PROFILE_COUNT
  fi
  ;;
esac
: "${BASHUNIT_TEST_TIMEOUT:=${TEST_TIMEOUT:=$_BASHUNIT_DEFAULT_TEST_TIMEOUT}}"
: "${BASHUNIT_RETRY:=$_BASHUNIT_DEFAULT_RETRY}"
: "${BASHUNIT_RANDOM_ORDER:=$_BASHUNIT_DEFAULT_RANDOM_ORDER}"
: "${BASHUNIT_SEED:=$_BASHUNIT_DEFAULT_SEED}"
: "${BASHUNIT_ORDER_BY:=$_BASHUNIT_DEFAULT_ORDER_BY}"
: "${BASHUNIT_FAIL_ON_FLAKY:=$_BASHUNIT_DEFAULT_FAIL_ON_FLAKY}"
: "${BASHUNIT_REPEAT:=$_BASHUNIT_DEFAULT_REPEAT}"
: "${BASHUNIT_GHA_ANNOTATIONS:=$_BASHUNIT_DEFAULT_GHA_ANNOTATIONS}"
: "${BASHUNIT_REPORT_MD:=$_BASHUNIT_DEFAULT_REPORT_MD}"

# Only the outermost run writes annotations. A bashunit that a test starts has GITHUB_ACTIONS
# too, and would add the failures of its fixtures to the job log. Exported, because that run
# has to see it.
if [ -n "${_BASHUNIT_GHA_ANNOTATIONS_CLAIMED:-}" ]; then
  _BASHUNIT_IS_OUTERMOST_RUN=false
else
  _BASHUNIT_IS_OUTERMOST_RUN=true
fi
export _BASHUNIT_GHA_ANNOTATIONS_CLAIMED=1
: "${BASHUNIT_SHARD_INDEX:=$_BASHUNIT_DEFAULT_SHARD_INDEX}"
: "${BASHUNIT_SHARD_TOTAL:=$_BASHUNIT_DEFAULT_SHARD_TOTAL}"
: "${BASHUNIT_RERUN_FAILED:=$_BASHUNIT_DEFAULT_RERUN_FAILED}"
: "${BASHUNIT_CHANGED:=$_BASHUNIT_DEFAULT_CHANGED}"
: "${BASHUNIT_CHANGED_REF:=$_BASHUNIT_DEFAULT_CHANGED_REF}"
: "${BASHUNIT_EXCLUDE_FILTER:=$_BASHUNIT_DEFAULT_EXCLUDE_FILTER}"
: "${BASHUNIT_LIST_TESTS:=$_BASHUNIT_DEFAULT_LIST_TESTS}"
: "${BASHUNIT_LIST_FORMAT:=$_BASHUNIT_DEFAULT_LIST_FORMAT}"
: "${BASHUNIT_LIST_TAGS:=$_BASHUNIT_DEFAULT_LIST_TAGS}"
: "${BASHUNIT_SNAPSHOT_UPDATE:=$_BASHUNIT_DEFAULT_SNAPSHOT_UPDATE}"
: "${BASHUNIT_SNAPSHOT_CREATE:=$_BASHUNIT_DEFAULT_SNAPSHOT_CREATE}"
: "${BASHUNIT_SNAPSHOT_REPORT_UNUSED:=$_BASHUNIT_DEFAULT_SNAPSHOT_REPORT_UNUSED}"
# Support NO_COLOR standard (https://no-color.org)
if [ -n "${NO_COLOR:-}" ]; then
  BASHUNIT_NO_COLOR="true"
else
  : "${BASHUNIT_NO_COLOR:=$_BASHUNIT_DEFAULT_NO_COLOR}"
fi
