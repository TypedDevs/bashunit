#!/usr/bin/env bash

# Flag parsing for the default 'test' subcommand.

_BASHUNIT_MAIN_SUITE_ARGV=()
_BASHUNIT_MAIN_SUITE_PATHS_OUT=()

# An explicit path selecting no files must not fall back to another suite.
_BASHUNIT_MAIN_PATHS_GIVEN=false

# Whether this invocation named a seed, and whether it named an order. A seed
# selects nothing on its own, so one given without an order asks for the random
# order it is the seed of; an order the caller named explicitly still wins.
_BASHUNIT_MAIN_SEED_GIVEN=false
_BASHUNIT_MAIN_ORDER_GIVEN=false

# Prepend suite options so explicit flags win. Keep suite paths out of argv.
function bashunit::main::apply_suites() {
  _BASHUNIT_MAIN_SUITE_PATHS_OUT=()
  local -a suite_names=()
  local -a rest=()
  local has_suite=false

  while [ $# -gt 0 ]; do
    case "$1" in
    --suite)
      if [ -z "${2:-}" ]; then
        bashunit::main::abort_argument_error "%sError: --suite requires a name.%s\n" \
          "$_BASHUNIT_COLOR_FAILED" "$_BASHUNIT_COLOR_DEFAULT"
      fi
      has_suite=true
      suite_names[${#suite_names[@]}]="$2"
      shift
      ;;
    --list-suites)
      bashunit::suites::load ".bashunitrc"
      bashunit::suites::names
      exit 0
      ;;
    -*)
      rest[${#rest[@]}]="$1"
      # A required value can itself spell --suite or --list-suites.
      if [ "$#" -gt 1 ] && bashunit::main::option_takes_value "$1"; then
        shift
        rest[${#rest[@]}]="$1"
      fi
      ;;
    *)
      rest[${#rest[@]}]="$1"
      ;;
    esac
    shift
  done

  if [ "$has_suite" = false ]; then
    _BASHUNIT_MAIN_SUITE_ARGV=(${rest[@]+"${rest[@]}"})
    return 0
  fi

  bashunit::suites::load ".bashunitrc"

  local -a expanded=()
  local name entry path
  for name in ${suite_names[@]+"${suite_names[@]}"}; do
    bashunit::suites::resolve "$name"
    while IFS= read -r entry; do
      [ -z "$entry" ] && continue
      expanded[${#expanded[@]}]="$entry"
    done <<EOF
$_BASHUNIT_SUITE_ARGS_OUT
EOF
    for path in $_BASHUNIT_SUITE_PATHS_OUT; do
      _BASHUNIT_MAIN_SUITE_PATHS_OUT[${#_BASHUNIT_MAIN_SUITE_PATHS_OUT[@]}]="$path"
    done
  done

  _BASHUNIT_MAIN_SUITE_ARGV=(${expanded[@]+"${expanded[@]}"} ${rest[@]+"${rest[@]}"})
}

function bashunit::main::cmd_test() {
  unset _BASHUNIT_TEST_ARGUMENT_ERRORS
  local _BASHUNIT_TEST_ARGUMENT_ERRORS=true
  # Suite expansion updates this local copy, which also retains argv when expansion fails.
  local _BASHUNIT_MAIN_SUITE_ARGV
  _BASHUNIT_MAIN_SUITE_ARGV=("$@")
  local _BASHUNIT_WATCH_CALLER="${_BASHUNIT_WATCH_PARENT_PID:-}"
  unset _BASHUNIT_WATCH_PARENT_PID
  local _BASHUNIT_RERUN_FULL_RUN=false
  local filter=""
  local exact_id=""
  local cli_output_format="" cli_list_format=""
  local _BASHUNIT_EXACT_FUNCTION=""
  export -n _BASHUNIT_EXACT_FUNCTION
  local tag_filter=""
  local exclude_tag_filter=""
  local -a _BASHUNIT_CLI_EXCLUDE_FILTERS=()
  local _bashunit_cli_exclude_filter_count=0
  local IFS=$' \t\n'
  local -a raw_args=()
  local raw_args_count=0
  local -a args=()
  local args_count=0
  local assert_fn=""
  local deprecated_assert_form=""
  local _bashunit_coverage_opt_set=false
  local _rerun_explicit_scope=""

  bashunit::main::apply_suites "$@"
  set -- ${_BASHUNIT_MAIN_SUITE_ARGV[@]+"${_BASHUNIT_MAIN_SUITE_ARGV[@]}"}

  bashunit::main::parse_test_options "$@"
  if [ "$raw_args_count" -eq 0 ] && [ -z "$exact_id" ] && [ -z "$assert_fn" ]; then
    local suite_path
    for suite_path in ${_BASHUNIT_MAIN_SUITE_PATHS_OUT[@]+"${_BASHUNIT_MAIN_SUITE_PATHS_OUT[@]}"}; do
      raw_args[raw_args_count]="$suite_path"
      raw_args_count=$((raw_args_count + 1))
    done
  fi
  bashunit::main::reconcile_test_options
  bashunit::main::expand_test_paths
  bashunit::main::require_full_run_for_snapshots
  bashunit::main::select_rerun_paths
  _BASHUNIT_TEST_ARGUMENT_ERRORS=false
  bashunit::main::load_bootstrap
  # It can change the settings.
  bashunit::main::validate_boolean_settings_or_exit
  bashunit::main::validate_number_settings_or_exit
  bashunit::main::dispatch_test_run
}

_BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=0

# Appends unconsumed arguments to the caller's raw_args array.
function bashunit::main::parse_test_options() {
  local parse_option
  while [ "$#" -gt 0 ]; do
    if [ "$#" -lt 2 ] && bashunit::main::option_takes_value "$1"; then
      bashunit::main::abort_argument_error 'Error: %s requires a value.\n' "$1"
    fi

    case "$1" in
    -e | --env | --boot)
      # Support: --env "bootstrap.sh arg1 arg2"
      local boot_file="${2%% *}"
      local boot_args="${2#* }"
      if [ "$boot_args" != "$2" ]; then
        BASHUNIT_BOOTSTRAP_ARGS="$boot_args"
        export -n BASHUNIT_BOOTSTRAP_ARGS
      fi
      # Validate the bootstrap before sourcing so missing files fail clearly.
      if [ ! -f "$boot_file" ] || [ ! -r "$boot_file" ]; then
        bashunit::main::report_unreadable_bootstrap "$boot_file" "$2"
      fi
      # Export all variables from the env file so they're available in subshells
      # (e.g., process substitution used in load_test_files)
      bashunit::main::run_bootstrap "$boot_file" allexport "$@"
      # The options are validated next, and the bootstrap may have set pipefail.
      bashunit::runner::_supports_reliable_pipefail || set +o pipefail
      _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
      ;;
    -*)
      for parse_option in \
        bashunit::main::parse_test_selection_option \
        bashunit::main::parse_test_execution_option \
        bashunit::main::parse_test_console_option \
        bashunit::main::parse_test_report_option \
        bashunit::main::parse_test_environment_option \
        bashunit::main::parse_test_coverage_option; do
        "$parse_option" "$@"
        if [ "$_BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT" -gt 0 ]; then break; fi
      done
      if [ "$_BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT" -eq 0 ]; then
        bashunit::main::abort_unknown_option "$1" "test"
      fi
      ;;
    *)
      raw_args[raw_args_count]="$1"
      raw_args_count=$((raw_args_count + 1))
      _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=1
      ;;
    esac

    shift "$_BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT"
  done
}

_BASHUNIT_MAIN_OPTION_VALUE_OUT=""

# Writes the value of an option that also works without one into the slot, and how many
# arguments it takes. Behind a space, what looks like an option is no value.
# Arguments: $1 - the option, maybe with "=<value>", $2 - the argument behind it
function bashunit::main::optional_value_to_slot() {
  _BASHUNIT_MAIN_OPTION_VALUE_OUT=""
  _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=1
  case "$1" in
  *=*)
    _BASHUNIT_MAIN_OPTION_VALUE_OUT=${1#*=}
    return 0
    ;;
  esac
  case "${2:-}" in
  '' | -*) ;;
  *)
    _BASHUNIT_MAIN_OPTION_VALUE_OUT=$2
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  esac
}

# Like optional_value_to_slot, but an existing path behind a space is the path of the
# run. A ref or a log with the name of a file has to be written behind the "=".
function bashunit::main::optional_value_no_path_to_slot() {
  bashunit::main::optional_value_to_slot "$@"
  if [ "$_BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT" -eq 2 ] && [ -e "$2" ]; then
    _BASHUNIT_MAIN_OPTION_VALUE_OUT=""
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=1
  fi
}

# Strip the export attribute so nested bashunit runs cannot inherit run-mode flags.
# This also clears the attribute set by an allexport load of an env file.
# Updates the caller's assertion name and test selection filters.
function bashunit::main::parse_test_selection_option() {
  _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=1
  case "$1" in
  -a | --assert)
    # Keep the deprecated form until bashunit assert can accept the test-level
    # flags this parser supports, including --env and --no-parallel.
    # Quote the invocation the user typed, including the inferred test subcommand.
    deprecated_assert_form="bashunit $1"
    if [ "${_SUBCOMMAND_IS_EXPLICIT:-false}" = "true" ]; then
      deprecated_assert_form="bashunit test $1"
    fi
    bashunit::env::warn_deprecated \
      "\`$deprecated_assert_form\`" "\`bashunit assert\`"
    assert_fn="$2"
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  --id)
    if [ -z "${2:-}" ] || [ -n "$exact_id" ]; then
      bashunit::main::abort_argument_error \
        '%s\n' 'Error: --id requires one path::function value and cannot be repeated.'
    fi
    exact_id="$2"
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  -f | --filter)
    filter="$2"
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  --exclude-filter)
    # One flag is one filter. Keep CLI values in an array so a comma in a
    # function name stays literal; BASHUNIT_EXCLUDE_FILTER keeps its existing
    # comma-separated configuration format.
    _BASHUNIT_CLI_EXCLUDE_FILTERS[_bashunit_cli_exclude_filter_count]="$2"
    _bashunit_cli_exclude_filter_count=$((_bashunit_cli_exclude_filter_count + 1))
    # export -n like every other flag: find_total_tests reads this
    # from a plain subshell, which inherits it without exporting, and a real
    # export would leak into nested ./bashunit runs.
    export -n BASHUNIT_EXCLUDE_FILTER
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  --tag)
    bashunit::main::require_valid_tag_expression_or_exit "$2"
    if [ -z "$tag_filter" ]; then
      tag_filter="$2"
    else
      tag_filter="$tag_filter,$2"
    fi
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  --exclude-tag)
    if [ -z "$exclude_tag_filter" ]; then
      exclude_tag_filter="$2"
    else
      exclude_tag_filter="$exclude_tag_filter,$2"
    fi
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  --shard)
    bashunit::main::set_shard_or_exit "$2"
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  --rerun-failed)
    BASHUNIT_RERUN_FAILED=true
    export -n BASHUNIT_RERUN_FAILED
    ;;
  --changed | --changed=*)
    BASHUNIT_CHANGED=true
    export -n BASHUNIT_CHANGED
    bashunit::main::optional_value_no_path_to_slot "$@"
    if [ -n "$_BASHUNIT_MAIN_OPTION_VALUE_OUT" ]; then
      BASHUNIT_CHANGED_REF=$_BASHUNIT_MAIN_OPTION_VALUE_OUT
      export -n BASHUNIT_CHANGED_REF
    fi
    ;;
  *) _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=0 ;;
  esac
}

function bashunit::main::parse_test_execution_option() {
  _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=1
  case "$1" in
  --sandbox)
    BASHUNIT_SANDBOX=true
    export -n BASHUNIT_SANDBOX
    ;;
  --sandbox-allow)
    # Repeatable and comma separated; both forms end up in one list.
    if [ -z "$BASHUNIT_SANDBOX_ALLOW" ]; then
      BASHUNIT_SANDBOX_ALLOW="$2"
    else
      BASHUNIT_SANDBOX_ALLOW="$BASHUNIT_SANDBOX_ALLOW,$2"
    fi
    export -n BASHUNIT_SANDBOX_ALLOW
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  -S | --stop-on-failure)
    # Stop flags stay in this process. Clear any allexport attribute so a nested
    # bashunit run can complete and persist its own failures.
    BASHUNIT_STOP_ON_FAILURE=true
    export -n BASHUNIT_STOP_ON_FAILURE
    ;;
  --pass-with-no-tests)
    # Match jest/vitest's passWithNoTests spelling.
    BASHUNIT_PASS_WITH_NO_TESTS=true
    export -n BASHUNIT_PASS_WITH_NO_TESTS
    ;;
  -p | --parallel)
    BASHUNIT_PARALLEL_RUN=true
    export -n BASHUNIT_PARALLEL_RUN
    ;;
  -j | --jobs)
    BASHUNIT_PARALLEL_RUN=true
    export -n BASHUNIT_PARALLEL_RUN
    # "auto" caps at the detected core count; wait_for_job_slot needs an
    # integer, so resolve it here rather than leaking the string downstream.
    if [ "$2" = "auto" ]; then
      BASHUNIT_PARALLEL_JOBS="$(bashunit::check_os::nproc)"
      export -n BASHUNIT_PARALLEL_JOBS
    else
      BASHUNIT_PARALLEL_JOBS="$2"
      export -n BASHUNIT_PARALLEL_JOBS
    fi
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  --no-parallel)
    BASHUNIT_PARALLEL_RUN=false
    export -n BASHUNIT_PARALLEL_RUN
    ;;
  --test-timeout)
    BASHUNIT_TEST_TIMEOUT="$2"
    export -n BASHUNIT_TEST_TIMEOUT
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  --retry)
    BASHUNIT_RETRY="$2"
    export -n BASHUNIT_RETRY
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  --repeat)
    BASHUNIT_REPEAT="$2"
    export -n BASHUNIT_REPEAT
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  --random-order)
    BASHUNIT_RANDOM_ORDER=true
    export -n BASHUNIT_RANDOM_ORDER
    _BASHUNIT_MAIN_ORDER_GIVEN=true
    ;;
  --order-by)
    BASHUNIT_ORDER_BY="$2"
    export -n BASHUNIT_ORDER_BY
    _BASHUNIT_MAIN_ORDER_GIVEN=true
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  --seed)
    BASHUNIT_SEED="$2"
    export -n BASHUNIT_SEED
    _BASHUNIT_MAIN_SEED_GIVEN=true
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  --fail-on-risky)
    BASHUNIT_FAIL_ON_RISKY=true
    export -n BASHUNIT_FAIL_ON_RISKY
    ;;
  --fail-on-flaky)
    BASHUNIT_FAIL_ON_FLAKY=true
    export -n BASHUNIT_FAIL_ON_FLAKY
    ;;
  *) _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=0 ;;
  esac
}

# Updates the caller's requested output and list formats.
function bashunit::main::parse_test_console_option() {
  _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=1
  case "$1" in
  -s | --simple)
    BASHUNIT_SIMPLE_OUTPUT=true
    export -n BASHUNIT_SIMPLE_OUTPUT
    ;;
  --detailed)
    BASHUNIT_SIMPLE_OUTPUT=false
    export -n BASHUNIT_SIMPLE_OUTPUT
    ;;
  --output)
    cli_output_format="$2"
    BASHUNIT_OUTPUT_FORMAT="$2"
    export -n BASHUNIT_OUTPUT_FORMAT
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  --debug | --debug=*)
    bashunit::main::optional_value_no_path_to_slot "$@"
    if [ -n "$_BASHUNIT_MAIN_OPTION_VALUE_OUT" ]; then
      exec >"$_BASHUNIT_MAIN_OPTION_VALUE_OUT" 2>&1
    fi
    set -x
    ;;
  --list | --dry-run)
    BASHUNIT_LIST_TESTS=true
    export -n BASHUNIT_LIST_TESTS
    ;;
  --list-format)
    cli_list_format="$2"
    BASHUNIT_LIST_FORMAT="$2"
    export -n BASHUNIT_LIST_FORMAT
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  --list-tags)
    # Implies --list: the answer comes from scanning the selected files, and
    # nothing may run to produce it.
    BASHUNIT_LIST_TAGS=true
    BASHUNIT_LIST_TESTS=true
    export -n BASHUNIT_LIST_TAGS
    export -n BASHUNIT_LIST_TESTS
    ;;
  --no-output)
    BASHUNIT_NO_OUTPUT=true
    export -n BASHUNIT_NO_OUTPUT
    ;;
  -vvv | --verbose)
    BASHUNIT_VERBOSE=true
    export -n BASHUNIT_VERBOSE
    ;;
  -h | --help)
    bashunit::console_header::print_test_help
    exit 0
    ;;
  --show-skipped)
    BASHUNIT_SHOW_SKIPPED=true
    export -n BASHUNIT_SHOW_SKIPPED
    ;;
  --show-incomplete)
    BASHUNIT_SHOW_INCOMPLETE=true
    export -n BASHUNIT_SHOW_INCOMPLETE
    ;;
  --failures-only)
    BASHUNIT_FAILURES_ONLY=true
    export -n BASHUNIT_FAILURES_ONLY
    ;;
  --profile)
    BASHUNIT_PROFILE=true
    export -n BASHUNIT_PROFILE
    ;;
  --show-output)
    BASHUNIT_SHOW_OUTPUT_ON_FAILURE=true
    export -n BASHUNIT_SHOW_OUTPUT_ON_FAILURE
    ;;
  --no-output-on-failure)
    BASHUNIT_SHOW_OUTPUT_ON_FAILURE=false
    export -n BASHUNIT_SHOW_OUTPUT_ON_FAILURE
    ;;
  --no-progress)
    BASHUNIT_NO_PROGRESS=true
    export -n BASHUNIT_NO_PROGRESS
    ;;
  --no-color)
    # shellcheck disable=SC2034
    BASHUNIT_NO_COLOR=true
    ;;
  *) _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=0 ;;
  esac
}

function bashunit::main::parse_test_report_option() {
  _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=1
  case "$1" in
  -u | --snapshot-update)
    BASHUNIT_SNAPSHOT_UPDATE=true
    export -n BASHUNIT_SNAPSHOT_UPDATE
    ;;
  --no-snapshot-create)
    BASHUNIT_SNAPSHOT_CREATE=false
    export -n BASHUNIT_SNAPSHOT_CREATE
    ;;
  --snapshot-prune)
    BASHUNIT_SNAPSHOT_PRUNE=true
    export -n BASHUNIT_SNAPSHOT_PRUNE
    ;;
  --snapshot-report-unused)
    BASHUNIT_SNAPSHOT_REPORT_UNUSED=true
    export -n BASHUNIT_SNAPSHOT_REPORT_UNUSED
    ;;
  --log-junit | --report-junit)
    BASHUNIT_LOG_JUNIT="$2"
    export -n BASHUNIT_LOG_JUNIT
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  --log-gha)
    BASHUNIT_LOG_GHA="$2"
    export -n BASHUNIT_LOG_GHA
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  --gha-annotations)
    BASHUNIT_GHA_ANNOTATIONS="$2"
    export -n BASHUNIT_GHA_ANNOTATIONS
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  -r | --report-html)
    BASHUNIT_REPORT_HTML="$2"
    export -n BASHUNIT_REPORT_HTML
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  --report-tap)
    BASHUNIT_REPORT_TAP="$2"
    export -n BASHUNIT_REPORT_TAP
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  --report-md)
    BASHUNIT_REPORT_MD="$2"
    export -n BASHUNIT_REPORT_MD
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  --report-json)
    BASHUNIT_REPORT_JSON="$2"
    export -n BASHUNIT_REPORT_JSON
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  *) _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=0 ;;
  esac
}

function bashunit::main::parse_test_environment_option() {
  _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=1
  case "$1" in
  -w | --watch)
    BASHUNIT_WATCH_MODE=true
    export -n BASHUNIT_WATCH_MODE
    ;;
  --strict)
    BASHUNIT_STRICT_MODE=true
    export -n BASHUNIT_STRICT_MODE
    ;;
  -R | --run-all)
    BASHUNIT_STOP_ON_ASSERTION_FAILURE=false
    export -n BASHUNIT_STOP_ON_ASSERTION_FAILURE
    ;;
  --skip-env-file)
    BASHUNIT_SKIP_ENV_FILE=true
    export -n BASHUNIT_SKIP_ENV_FILE
    ;;
  -l | --login)
    BASHUNIT_LOGIN_SHELL=true
    export -n BASHUNIT_LOGIN_SHELL
    ;;
  *) _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=0 ;;
  esac
}

# Sets the caller's coverage-output flag for reconciliation.
function bashunit::main::parse_test_coverage_option() {
  _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=1
  case "$1" in
  --coverage)
    # Don't export - prevents nested bashunit runs from inheriting coverage
    # shellcheck disable=SC2034
    BASHUNIT_COVERAGE=true
    ;;
  --coverage-paths)
    # shellcheck disable=SC2034
    BASHUNIT_COVERAGE_PATHS="$2"
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  --coverage-exclude)
    # shellcheck disable=SC2034
    BASHUNIT_COVERAGE_EXCLUDE="$2"
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  --coverage-report | --coverage-report=*)
    bashunit::main::optional_value_to_slot "$@"
    # shellcheck disable=SC2034
    BASHUNIT_COVERAGE_REPORT=${_BASHUNIT_MAIN_OPTION_VALUE_OUT:-$_BASHUNIT_DEFAULT_COVERAGE_REPORT}
    _bashunit_coverage_opt_set=true
    ;;
  --coverage-min)
    # shellcheck disable=SC2034
    BASHUNIT_COVERAGE_MIN="$2"
    _bashunit_coverage_opt_set=true
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  --coverage-diff)
    # The base ref is required rather than defaulted: an optional value would
    # make `--coverage-diff tests/` swallow the path as a ref.
    # shellcheck disable=SC2034
    BASHUNIT_COVERAGE_DIFF="$2"
    _bashunit_coverage_opt_set=true
    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
    ;;
  --no-coverage-report)
    # shellcheck disable=SC2034
    BASHUNIT_COVERAGE_REPORT=""
    ;;
  --coverage-report-html | --coverage-report-html=*)
    bashunit::main::optional_value_to_slot "$@"
    # shellcheck disable=SC2034
    BASHUNIT_COVERAGE_REPORT_HTML=${_BASHUNIT_MAIN_OPTION_VALUE_OUT:-coverage/html}
    _bashunit_coverage_opt_set=true
    ;;
  --coverage-report-cobertura | --coverage-report-cobertura=*)
    bashunit::main::optional_value_to_slot "$@"
    # shellcheck disable=SC2034
    BASHUNIT_COVERAGE_REPORT_COBERTURA=${_BASHUNIT_MAIN_OPTION_VALUE_OUT:-coverage/cobertura.xml}
    _bashunit_coverage_opt_set=true
    ;;
  *) _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=0 ;;
  esac
}

# Resolves option combinations and sets the caller's exact test path, if requested.
function bashunit::main::reconcile_test_options() {
  # Decided after the loop, not in the `--seed` branch: the order flag may be
  # typed on either side of the seed, and only the finished argv says whether
  # one was given at all.
  if [ "$_BASHUNIT_MAIN_SEED_GIVEN" = true ] && [ "$_BASHUNIT_MAIN_ORDER_GIVEN" = false ]; then
    BASHUNIT_RANDOM_ORDER=true
    export -n BASHUNIT_RANDOM_ORDER
  fi

  if bashunit::env::is_list_enabled && [ -n "$cli_output_format" ]; then
    if [ -n "$cli_list_format" ] && [ "$cli_list_format" != "$cli_output_format" ]; then
      bashunit::main::abort_argument_error '%s\n' 'Error: --output and --list-format must agree when listing tests.'
    fi
    case "$cli_output_format" in
    text | json)
      BASHUNIT_LIST_FORMAT="$cli_output_format"
      export -n BASHUNIT_LIST_FORMAT
      ;;
    esac
  fi

  bashunit::main::validate_config_or_exit

  # Auto-enable coverage when any coverage output option is specified
  if [ "$_bashunit_coverage_opt_set" = true ]; then
    # shellcheck disable=SC2034
    BASHUNIT_COVERAGE=true
  fi

  if [ -n "$exact_id" ]; then
    local id_path="${exact_id%::*}"
    _BASHUNIT_EXACT_FUNCTION=${exact_id##*::}
    _BASHUNIT_EXACT_FUNCTION=${_BASHUNIT_EXACT_FUNCTION//[%]3A/:}
    _BASHUNIT_EXACT_FUNCTION=${_BASHUNIT_EXACT_FUNCTION//[%]25/%}
    if [ "$id_path" = "$exact_id" ] || [ -z "$id_path" ] ||
      [ -z "$_BASHUNIT_EXACT_FUNCTION" ] || [ "$raw_args_count" -gt 0 ] || [ -n "$assert_fn" ]; then
      bashunit::main::abort_argument_error \
        '%s\n' 'Error: --id expects one path::function and cannot be used with another path or assert mode.'
    fi
    bashunit::main::require_existing_path_or_exit "$id_path"
    if [ ! -f "$id_path" ]; then
      bashunit::main::abort_argument_error '%s\n' 'Error: --id requires a regular test file.'
    fi
    args[0]="$id_path"
    args_count=1
    _BASHUNIT_MAIN_PATHS_GIVEN=true
  fi
}

_BASHUNIT_MAIN_TEST_AT_LINE_OUT=""

# Writes the name of the test at a line into the slot.
# Arguments: $1 - test file, $2 - line
function bashunit::main::test_at_line_or_exit() {
  _BASHUNIT_MAIN_TEST_AT_LINE_OUT=$(bashunit::helper::find_function_at_line "$1" "$2") || true
  if [ -z "$_BASHUNIT_MAIN_TEST_AT_LINE_OUT" ]; then
    bashunit::main::abort_argument_error "%sError: No test function found at line %s in %s%s\n" \
      "${_BASHUNIT_COLOR_FAILED}" "$2" "$1" "${_BASHUNIT_COLOR_DEFAULT}"
  fi
}

# Updates the caller's test paths, what each of them selects and the original rerun
# scope.
function bashunit::main::expand_test_paths() {
  bashunit::helper::reset_test_paths
  if [ "$raw_args_count" -gt 0 ]; then
    if [ -n "$assert_fn" ]; then
      # Assert mode: pass args as-is without file path processing
      args=("${raw_args[@]}")
      args_count="$raw_args_count"
    else
      _BASHUNIT_MAIN_PATHS_GIVEN=true
      # No `< <(...)` in this loop: Bash 3.x keeps each process substitution's
      # descriptor until the function returns, and Apple's Bash 3.2 corrupts
      # its heap near 256 of them.
      local arg parsed_path selection files
      for arg in "${raw_args[@]+"${raw_args[@]}"}"; do
        bashunit::helper::parse_file_path_filter "$arg"
        parsed_path=$_BASHUNIT_HELPER_PARSED_PATH_OUT
        selection=$_BASHUNIT_HELPER_PARSED_FILTER_OUT

        # Checked on the stripped path, so `tsets/a_test.sh::test_x` names the
        # file rather than the whole argument. Shared with `bench`.
        bashunit::main::require_existing_path_or_exit "$parsed_path"

        files=$parsed_path
        if [ ! -f "$parsed_path" ]; then
          files=$(bashunit::helper::find_files_recursive "$parsed_path" '*[tT]est.sh') || true
        fi
        case "$selection" in
        "__line__:"*)
          # A line belongs to the first file of a pattern.
          files=${files%%$'\n'*}
          bashunit::main::test_at_line_or_exit "$files" "${selection#__line__:}"
          selection="=$_BASHUNIT_MAIN_TEST_AT_LINE_OUT"
          ;;
        ?*) selection="~$selection" ;;
        esac

        bashunit::helper::add_test_path "$arg" "$files" "$selection"
      done
      bashunit::helper::merge_test_paths
      args=("${_BASHUNIT_HELPER_MERGED_FILES_OUT[@]+"${_BASHUNIT_HELPER_MERGED_FILES_OUT[@]}"}")
      args_count=${#args[@]}
    fi
  fi

  if [ "$raw_args_count" -eq 1 ]; then
    case "${raw_args[0]}" in
    /*) _rerun_explicit_scope="${raw_args[0]}" ;;
    *) _rerun_explicit_scope="$PWD/${raw_args[0]}" ;;
    esac
  fi
}

function bashunit::main::require_full_run_for_snapshots() {
  # A run that executes a subset resolves a subset of the snapshots, so every
  # snapshot the subset skipped would be reported as unused. Refusing beats
  # printing a list that invites deleting live files.
  if bashunit::env::is_snapshot_report_unused_enabled ||
    bashunit::env::is_snapshot_prune_enabled; then
    local _snapshot_flag="--snapshot-report-unused"
    if bashunit::env::is_snapshot_prune_enabled; then
      _snapshot_flag="--snapshot-prune"
    fi
    local _partial_flag=""
    [ -n "$filter" ] && _partial_flag="--filter"
    [ "${#_BASHUNIT_SELECTION_PATHS[@]}" -gt 0 ] && _partial_flag="a path with a test name or line"
    [ -n "$exact_id" ] && _partial_flag="--id"
    [ -n "${BASHUNIT_EXCLUDE_FILTER:-}" ] || [ "$_bashunit_cli_exclude_filter_count" -gt 0 ] &&
      _partial_flag="--exclude-filter"
    [ -n "$tag_filter" ] && _partial_flag="--tag"
    [ -n "$exclude_tag_filter" ] && _partial_flag="--exclude-tag"
    [ -n "${BASHUNIT_SHARD_INDEX:-}" ] && _partial_flag="--shard"
    bashunit::rerun::is_enabled && _partial_flag="--rerun-failed"
    bashunit::env::is_changed_enabled && _partial_flag="--changed"
    if [ -n "$_partial_flag" ]; then
      bashunit::main::abort_argument_error "%sError: %s needs a full run; %s only runs a subset.%s\n" \
        "${_BASHUNIT_COLOR_FAILED}" "$_snapshot_flag" "$_partial_flag" \
        "${_BASHUNIT_COLOR_DEFAULT}"
    fi
  fi
}

# Replaces the caller's test paths with the ones among them that failed in the saved
# run, or with all of these when no path was given. The runner then picks the
# functions; --filter and --tag still apply on top.
function bashunit::main::select_rerun_paths() {
  if [ -n "$assert_fn" ] || ! bashunit::rerun::is_enabled; then
    return 0
  fi
  if ! bashunit::rerun::load; then
    bashunit::main::abort_argument_error "%sError: cannot read the failed tests of the last run: '%s'.%s\n" \
      "$_BASHUNIT_COLOR_FAILED" "$(bashunit::rerun::cache_file)" "$_BASHUNIT_COLOR_DEFAULT"
  fi
  [ -z "$exact_id" ] || return 0

  local notice="No previously failing tests recorded; running the full suite."
  if bashunit::rerun::has_entries; then
    local -a files=()
    local file keys=""
    if [ "$raw_args_count" -gt 0 ]; then
      keys=$'\n'
      for file in "${args[@]+"${args[@]}"}"; do
        bashunit::helper::file_key_to_slot "$file"
        keys="$keys$_BASHUNIT_HELPER_FILE_KEY_OUT"$'\n'
      done
    fi
    while IFS= read -r file; do
      # Skip entries pointing at deleted files, don't crash.
      [ -n "$file" ] && [ -f "$file" ] || continue
      if [ -n "$keys" ]; then
        bashunit::helper::file_key_to_slot "$file"
        case "$keys" in *$'\n'"$_BASHUNIT_HELPER_FILE_KEY_OUT"$'\n'*) ;; *) continue ;; esac
      fi
      files[${#files[@]}]=$file
    done < <(bashunit::rerun::files)
    if [ "${#files[@]}" -gt 0 ]; then
      args=("${files[@]}")
      args_count=${#args[@]}
      return 0
    fi
    [ -n "$keys" ] || return 0
    _BASHUNIT_RERUN_ENTRIES=""
    notice="No previously failing tests recorded in these paths; running all of their tests."
  fi

  local notice_fd=1
  if bashunit::main::is_stdout_reserved; then notice_fd=2; fi
  printf "%s%s%s\n" "${_BASHUNIT_COLOR_SKIPPED}" "$notice" "${_BASHUNIT_COLOR_DEFAULT}" >&"$notice_fd"
}

function bashunit::main::load_bootstrap() {
  # require_bootstrap_setting_or_exit has refused any other file that is not there.
  if [ -f "${BASHUNIT_BOOTSTRAP:-}" ]; then
    bashunit::main::run_bootstrap "$BASHUNIT_BOOTSTRAP" ""
  fi
}

# Arguments: $1 - the bootstrap file, $2 - "allexport" to export what it sets, or empty,
#            $@ - the options that are not read yet
function bashunit::main::run_bootstrap() {
  # A source error under set -e or an explicit exit can prevent returning.
  # Leave a marker for the EXIT trap rather than adding a bash -n process to
  # every cold start.
  bashunit::env::enter_bootstrap "$1"
  # From here on only, or each command would get the variables of bashunit, too.
  [ -z "$2" ] || set -o allexport
  if bashunit::main::is_stdout_reserved "${@:3}"; then
    # shellcheck disable=SC2086
    bashunit::main::source_bootstrap ${BASHUNIT_BOOTSTRAP_ARGS:-} >&2
  else
    # shellcheck disable=SC2086
    bashunit::main::source_bootstrap ${BASHUNIT_BOOTSTRAP_ARGS:-}
  fi
  [ -z "$2" ] || set +o allexport
  bashunit::env::finish_bootstrap
}

# A function of its own: without arguments, `source` hands the file those of the function
# that calls it, such as "--boot".
function bashunit::main::source_bootstrap() {
  # shellcheck disable=SC1090
  source "$_BASHUNIT_LOADING_BOOTSTRAP"
}

# Whether stdout is for a document or a list, also when an option that is not read yet
# says so.
# Arguments: $@ - these options
function bashunit::main::is_stdout_reserved() {
  local BASHUNIT_OUTPUT_FORMAT="$BASHUNIT_OUTPUT_FORMAT"
  while [ "$#" -gt 0 ]; do
    case "$1" in
    --output) BASHUNIT_OUTPUT_FORMAT="${2:-}" ;;
    --list | --dry-run) return 0 ;;
    esac
    shift
  done
  bashunit::env::is_machine_output_enabled || bashunit::env::is_list_enabled
}

function bashunit::main::dispatch_test_run() {
  local _rerun_scope=""
  if [ "$raw_args_count" -eq 0 ]; then
    _rerun_scope="${BASHUNIT_DEFAULT_PATH:-}"
  elif [ "$raw_args_count" -eq 1 ]; then
    _rerun_scope="$_rerun_explicit_scope"
  fi
  if [ -z "$assert_fn" ] && [ -z "$exact_id" ] && [ -z "$filter" ] && [ -z "$tag_filter" ] &&
    [ -z "$exclude_tag_filter" ] && [ -z "${BASHUNIT_EXCLUDE_FILTER:-}" ] &&
    [ "$_bashunit_cli_exclude_filter_count" -eq 0 ] &&
    ! bashunit::env::is_shard_enabled && ! bashunit::env::is_changed_enabled &&
    ! bashunit::rerun::is_enabled && [ -d "$_rerun_scope" ]; then
    if [ "$_rerun_scope" -ef "${BASHUNIT_DEFAULT_PATH:-}" ] ||
      [ "$_rerun_scope" -ef "${BASHUNIT_WORKING_DIR:-$PWD}" ]; then
      _BASHUNIT_RERUN_FULL_RUN=true
    fi
  fi

  if [ "${BASHUNIT_NO_OUTPUT:-false}" = true ]; then
    exec >/dev/null 2>&1
  fi

  # Disable strict mode for test execution to allow:
  # - Empty array expansion (set +u)
  # - Non-zero exit codes from failing tests (set +e)
  # - Pipe failures in test output (set +o pipefail)
  set +euo pipefail
  if [ -n "$assert_fn" ]; then
    # Disable coverage for assert mode - it's meant for running single assertions,
    # not tracking code coverage. This also prevents issues when parent bashunit
    # runs with coverage and calls subprocess bashunit with -a flag.
    BASHUNIT_COVERAGE=false
    export -n BASHUNIT_COVERAGE
    bashunit::main::exec_assert "$assert_fn" ${args+"${args[@]}"}
  else
    if [ "${BASHUNIT_WATCH_MODE:-false}" = true ]; then
      bashunit::main::watch_loop \
        "$filter" "$tag_filter" "$exclude_tag_filter" \
        ${args+"${args[@]}"}
    else
      if [ "$args_count" -gt 0 ]; then
        bashunit::main::exec_tests \
          "$filter" "$tag_filter" "$exclude_tag_filter" \
          "${args[@]}"
      else
        bashunit::main::exec_tests \
          "$filter" "$tag_filter" "$exclude_tag_filter"
      fi
    fi
  fi
}

#############################
# Subcommand: bench
#############################
