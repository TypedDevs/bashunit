#!/usr/bin/env bash

# Flag parsing for the default 'test' subcommand.

# The argv the suite pre-scan produces, read by cmd_test below.
_BASHUNIT_MAIN_SUITE_ARGV=()

# Whether the caller named a path of their own. Zero test files then means "what
# you asked for holds no tests", which is an answer; without it the run falls
# back to BASHUNIT_DEFAULT_PATH, and asking for one directory and being given
# another one's results is not (#1263).
_BASHUNIT_MAIN_PATHS_GIVEN=false

# Whether this invocation named a seed, and whether it named an order. A seed
# selects nothing on its own, so one given without an order asks for the random
# order it is the seed of; an order the caller named explicitly still wins.
_BASHUNIT_MAIN_SEED_GIVEN=false
_BASHUNIT_MAIN_ORDER_GIVEN=false

##
# Resolves `--suite <name>` (repeatable) and `--list-suites` before the main
# parse loop and rewrites argv into _BASHUNIT_MAIN_SUITE_ARGV.
#
# The suites' own options are placed FIRST, so a flag the caller typed is
# parsed later and wins -- the documented precedence is
# CLI flags > suite settings > global .bashunitrc > .env > defaults. An
# explicit path argument likewise replaces the suites' paths rather than
# adding to them.
#
# `--list-suites` prints and exits here: it is a query about the config file,
# and nothing below it in the run has anything to add.
##
function bashunit::main::apply_suites() {
  local -a suite_names=()
  local -a rest=()
  local -a cli_paths=()
  local has_suite=false

  while [ $# -gt 0 ]; do
    case "$1" in
    --suite)
      if [ -z "${2:-}" ]; then
        bashunit::main::abort_argument_error "%sError: --suite requires a name.%s\n" \
          "${_BASHUNIT_COLOR_FAILED:-}" "${_BASHUNIT_COLOR_DEFAULT:-}"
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
      ;;
    *)
      cli_paths[${#cli_paths[@]}]="$1"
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
  local -a suite_paths=()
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
      suite_paths[${#suite_paths[@]}]="$path"
    done
  done

  # Only when the caller named no path of their own: an explicit path is the
  # more specific instruction, the same way an explicit flag is.
  if [ "${#cli_paths[@]}" -eq 0 ]; then
    for path in ${suite_paths[@]+"${suite_paths[@]}"}; do
      expanded[${#expanded[@]}]="$path"
    done
  fi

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

  # Named suites are resolved into plain flags and paths before anything is
  # parsed, so the loop below never has to know about them.
  bashunit::main::apply_suites "$@"
  set -- ${_BASHUNIT_MAIN_SUITE_ARGV[@]+"${_BASHUNIT_MAIN_SUITE_ARGV[@]}"}

  bashunit::main::parse_test_options "$@"
  bashunit::main::reconcile_test_options
  bashunit::main::expand_test_paths
  bashunit::main::require_full_run_for_snapshots
  bashunit::main::select_rerun_paths
  _BASHUNIT_TEST_ARGUMENT_ERRORS=false
  bashunit::main::load_test_bootstrap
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
      # A missing bootstrap used to leak a raw `source` error, abort the rest of
      # the parse and exit 0 with no tests run at all (#875).
      if [ ! -f "$boot_file" ] || [ ! -r "$boot_file" ]; then
        bashunit::main::report_unreadable_bootstrap "$boot_file" "$2"
      fi
      # Export all variables from the env file so they're available in subshells
      # (e.g., process substitution used in load_test_files)
      set -o allexport
      # Two ways this never returns: a syntax error makes `source` return
      # non-zero, which ends the shell because `set -e` is active here, and a
      # bare `exit` in the file ends it regardless. Either way nothing below
      # runs, so the marker is what the EXIT trap reports when it was never
      # cleared (#1181).
      _BASHUNIT_LOADING_BOOTSTRAP="$boot_file"
      # shellcheck disable=SC1090,SC2086
      source "$boot_file" ${BASHUNIT_BOOTSTRAP_ARGS:-}
      _BASHUNIT_LOADING_BOOTSTRAP=""
      set +o allexport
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

# Strip the export attribute so nested bashunit runs cannot inherit run-mode flags.
# This also clears the attribute set by an allexport load of an env file.
# Updates the caller's assertion name and test selection filters.
function bashunit::main::parse_test_selection_option() {
  _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=1
  case "$1" in
  -a | --assert)
    # Superseded by the `bashunit assert` subcommand. The help text has said
    # "deprecated" since that subcommand landed without ever warning at
    # runtime, which is how a deprecation stays put forever.
    #
    # Not a pure rename: this path goes through cmd_test's parser, so it also
    # accepts test-level flags (`--env`, `--no-parallel`). `bashunit assert`
    # forwards everything to the assertion instead. Removing this form needs
    # that gap closed first.
    #
    # Quote back the invocation that was typed: `bashunit -a` reaches here
    # through the inferred `test` subcommand, and naming a command the user
    # never ran reads like a warning about something else (#1366).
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
    # comma-separated configuration format (#1340).
    _BASHUNIT_CLI_EXCLUDE_FILTERS[_bashunit_cli_exclude_filter_count]="$2"
    _bashunit_cli_exclude_filter_count=$((_bashunit_cli_exclude_filter_count + 1))
    # export -n like every other flag (#839): find_total_tests reads this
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
  --changed)
    BASHUNIT_CHANGED=true
    export -n BASHUNIT_CHANGED
    # The ref is optional, so $2 is only taken when it cannot be the run's path
    # argument: an existing path there is a path, never a ref. A ref that also
    # names a file on disk has to be written as `--changed ./main` or set
    # through BASHUNIT_CHANGED_REF.
    if [ -n "${2:-}" ] && [ "${2#-}" = "${2:-}" ] && [ ! -e "$2" ]; then
      BASHUNIT_CHANGED_REF="$2"
      export -n BASHUNIT_CHANGED_REF
      _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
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
    # This-process-only: parallel stop uses a flag file and sync stop uses
    # exit codes, so no child process needs it — exported (including via an
    # allexport .env load, hence export -n) it leaked into nested bashunit
    # runs, aborting them before rerun::persist could write
    # .bashunit/last-failed (broke verify's acceptance tests, #834).
    BASHUNIT_STOP_ON_FAILURE=true
    export -n BASHUNIT_STOP_ON_FAILURE
    ;;
  --pass-with-no-tests)
    # Named after jest's and vitest's --passWithNoTests so nobody has to learn
    # a third spelling for the same idea (#1263).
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
  --debug)
    local output_file="${2:-}"
    if [ -n "$output_file" ] && [ "${output_file:0:1}" != "-" ] && [ ! -e "$output_file" ]; then
      exec >"$output_file" 2>&1
      _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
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
  --coverage-report)
    # The value is optional, matching --coverage-report-html below and the
    # `[file]` notation the docs use. Reading "$2" unconditionally aborted the
    # run with `$2: unbound variable`, or took a following flag as the path.
    # shellcheck disable=SC2034
    case "${2:-}" in
    '' | -*)
      BASHUNIT_COVERAGE_REPORT="$_BASHUNIT_DEFAULT_COVERAGE_REPORT"
      ;;
    *)
      BASHUNIT_COVERAGE_REPORT="$2"
      _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
      ;;
    esac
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
  --coverage-report-html)
    # shellcheck disable=SC2034
    # Use default if no value provided or next arg is a flag
    if [ -z "${2:-}" ]; then
      BASHUNIT_COVERAGE_REPORT_HTML="coverage/html"
    else
      case "${2:-}" in
      -*)
        BASHUNIT_COVERAGE_REPORT_HTML="coverage/html"
        ;;
      *)
        BASHUNIT_COVERAGE_REPORT_HTML="$2"
        _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
        ;;
      esac
    fi
    _bashunit_coverage_opt_set=true
    ;;
  --coverage-report-cobertura)
    # shellcheck disable=SC2034
    # Use default if no value provided or next arg is a flag
    if [ -z "${2:-}" ]; then
      BASHUNIT_COVERAGE_REPORT_COBERTURA="coverage/cobertura.xml"
    else
      case "${2:-}" in
      -*)
        BASHUNIT_COVERAGE_REPORT_COBERTURA="coverage/cobertura.xml"
        ;;
      *)
        BASHUNIT_COVERAGE_REPORT_COBERTURA="$2"
        _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2
        ;;
      esac
    fi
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

# Updates the caller's test paths, inline filter and original rerun scope.
function bashunit::main::expand_test_paths() {
  # Expand positional arguments and extract inline filters
  # Skip filter parsing for assert mode - args are not file paths
  local inline_filter=""
  local inline_filter_file=""
  if [ "$raw_args_count" -gt 0 ]; then
    if [ -n "$assert_fn" ]; then
      # Assert mode: pass args as-is without file path processing
      args=("${raw_args[@]}")
      args_count="$raw_args_count"
    else
      # Test mode: process file paths and extract inline filters
      _BASHUNIT_MAIN_PATHS_GIVEN=true
      # No `< <(...)` in this loop: Bash 3.x keeps each process substitution's
      # descriptor until the function returns, and Apple's Bash 3.2 corrupts
      # its heap near 256 of them (#1461).
      local arg
      for arg in "${raw_args[@]+"${raw_args[@]}"}"; do
        local parsed_path parsed_filter
        bashunit::helper::parse_file_path_filter "$arg"
        parsed_path=$_BASHUNIT_HELPER_PARSED_PATH_OUT
        parsed_filter=$_BASHUNIT_HELPER_PARSED_FILTER_OUT

        # If an inline filter was found, store it
        if [ -n "$parsed_filter" ]; then
          inline_filter="$parsed_filter"
          inline_filter_file="$parsed_path"
        fi

        # Checked on the stripped path, so `tsets/a_test.sh::test_x` names the
        # file rather than the whole argument (#1263). Shared with `bench`.
        bashunit::main::require_existing_path_or_exit "$parsed_path"

        local file files
        files=$(bashunit::helper::find_files_recursive "$parsed_path" '*[tT]est.sh') || true
        while IFS= read -r file; do
          [ -n "$file" ] || continue
          args[args_count]="$file"
          args_count=$((args_count + 1))
        done <<<"$files"
      done

      # Resolve line number filter to function name
      case "$inline_filter" in
      "__line__:"*)
        local line_number="${inline_filter#__line__:}"
        local resolved_file="${inline_filter_file}"

        # If the file path was a pattern, use the first resolved file
        if [ "$args_count" -gt 0 ]; then
          resolved_file="${args[0]}"
        fi

        inline_filter=$(bashunit::helper::find_function_at_line "$resolved_file" "$line_number")
        if [ -z "$inline_filter" ]; then
          bashunit::main::abort_argument_error "%sError: No test function found at line %s in %s%s\n" \
            "${_BASHUNIT_COLOR_FAILED}" "$line_number" "$resolved_file" "${_BASHUNIT_COLOR_DEFAULT}"
        fi
        ;;
      esac

      # Use inline filter if no -f filter was provided
      if [ -z "$filter" ] && [ -n "$inline_filter" ]; then
        filter="$inline_filter"
      fi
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
    [ -n "$exact_id" ] && _partial_flag="--id"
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

# Replaces the caller's test paths with those from the saved failing run.
function bashunit::main::select_rerun_paths() {
  # --rerun-failed: restrict discovery to the files recorded as failing last
  # run. Function-level filtering happens in the runner; --filter/--tag still
  # apply on top. With no recorded failures, fall back to the full suite.
  if [ -z "$assert_fn" ] && bashunit::rerun::is_enabled; then
    bashunit::rerun::load
    if [ -z "$exact_id" ] && bashunit::rerun::has_entries; then
      local -a _rerun_files=()
      local _rerun_file
      while IFS= read -r _rerun_file; do
        [ -z "$_rerun_file" ] && continue
        # Skip entries pointing at deleted files, don't crash.
        [ -f "$_rerun_file" ] || continue
        _rerun_files[${#_rerun_files[@]}]="$_rerun_file"
      done < <(bashunit::rerun::files)
      if [ "${#_rerun_files[@]}" -gt 0 ]; then
        args=("${_rerun_files[@]}")
        args_count=${#args[@]}
      fi
    elif [ -z "$exact_id" ]; then
      local notice_fd=1
      if bashunit::env::is_json_output_enabled; then notice_fd=2; fi
      printf "%sNo previously failing tests recorded; running the full suite.%s\n" \
        "${_BASHUNIT_COLOR_SKIPPED}" "${_BASHUNIT_COLOR_DEFAULT}" >&"$notice_fd"
    fi
  fi
}

function bashunit::main::load_test_bootstrap() {
  # Optional bootstrap. Absent is fine -- BASHUNIT_BOOTSTRAP defaults to
  # tests/bootstrap.sh, which most projects do not have. Present but broken is
  # not: `[ -f ] && source` swallowed the failure, so a bootstrap with a syntax
  # error left the run with no tests, no summary and exit 0, and CI passed
  # having executed nothing (#1179).
  if [ -f "${BASHUNIT_BOOTSTRAP:-}" ]; then
    # Two ways this never returns: a syntax error makes `source` return
    # non-zero, which ends the shell because `set -e` is active here, and a
    # bare `exit` in the file ends it regardless of `set -e`. Either way
    # nothing after the call runs, and the run ended with no tests, no summary
    # and exit 0 (#1179). Pre-validating with `bash -n` would cost an
    # interpreter fork on every invocation, which the cold-start budget
    # forbids, so leave a marker and let the EXIT trap notice it was never
    # cleared.
    _BASHUNIT_LOADING_BOOTSTRAP="$BASHUNIT_BOOTSTRAP"
    # shellcheck disable=SC1090,SC2086
    source "$BASHUNIT_BOOTSTRAP" ${BASHUNIT_BOOTSTRAP_ARGS:-}
    _BASHUNIT_LOADING_BOOTSTRAP=""
  fi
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
