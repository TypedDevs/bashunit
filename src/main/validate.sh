#!/usr/bin/env bash

# Input validation shared by every subcommand parser: unknown options, integer and path checks, shard parsing.

function bashunit::main::abort_argument_error() {
  local diagnostic
  # Each caller supplies a literal format and passes user input as separate arguments.
  # shellcheck disable=SC2059
  diagnostic=$(printf "$@")
  # From a file with Windows line ends. The terminal would write over the message.
  diagnostic=${diagnostic//$'\r'/\\r}
  printf '%s\n' "$diagnostic" >&2
  if [ "${_BASHUNIT_TEST_ARGUMENT_ERRORS:-false}" = true ] &&
    bashunit::main::wants_argument_json "${_BASHUNIT_MAIN_SUITE_ARGV[@]+"${_BASHUNIT_MAIN_SUITE_ARGV[@]}"}"; then
    bashunit::reports::__json_escape_to_slot "$diagnostic"
    printf '{"outcome":"invalid_arguments","diagnostic":"%s"}\n' "$_BASHUNIT_REPORTS_JSON_ESCAPE_OUT"
  fi
  exit 1
}

function bashunit::main::wants_argument_json() {
  local format="${BASHUNIT_OUTPUT_FORMAT:-}"
  local query="${BASHUNIT_LIST_TESTS:-false}"
  while [ $# -gt 0 ]; do
    case "$1" in
    --output)
      format="${2:-}"
      if [ $# -gt 1 ]; then shift; fi
      ;;
    --list | --dry-run | --list-tags | --list-suites | -h | --help)
      query=true
      ;;
    *)
      if bashunit::main::option_takes_value "$1" && [ $# -gt 1 ]; then shift; fi
      ;;
    esac
    shift
  done
  [ "$format" = json ] && [ "$query" = false ]
}


##
# Prints an "unknown option" error and exits non-zero.
# Arguments: $1 - the offending argument, $2 - subcommand to name in the hint
##
function bashunit::main::abort_unknown_option() {
  local closest end="."
  # An option up to 0.x
  case "$2:$1" in
  test:-a | test:--assert | test:--assert=*)
    bashunit::main::abort_argument_error \
      "%sError: '%s' is no option of 'bashunit test' any more. Use 'bashunit assert <function> <args>'.%s\n" \
      "${_BASHUNIT_COLOR_FAILED}" "${1%%=*}" "${_BASHUNIT_COLOR_DEFAULT}"
    ;;
  esac
  case "$1" in
  # Only long options take their value like this.
  -[!-]=*) closest="${1%%=*} ${1#*=}" ;;
  *) closest=$(bashunit::suggest::closest_option "$1" "$2") ;;
  esac
  if [ "$closest" = "${1%%=*}" ]; then
    bashunit::main::abort_argument_error "%sError: option '%s' takes no value, but got '%s'.%s\n" \
      "${_BASHUNIT_COLOR_FAILED}" "$closest" "${1#*=}" "${_BASHUNIT_COLOR_DEFAULT}"
  fi
  [ -z "$closest" ] || end=", did you mean '$closest'?"
  bashunit::main::abort_argument_error \
    "%sError: unknown option '%s'%s Run 'bashunit %s --help' to list the available options.%s\n" \
    "${_BASHUNIT_COLOR_FAILED}" "$1" "$end" "$2" "${_BASHUNIT_COLOR_DEFAULT}"
}

# The largest number that Bash can calculate with. A seed can be a time in nanoseconds.
_BASHUNIT_MAIN_MAX_SEED=9223372036854775807

##
# Exits non-zero unless the value is a non-negative integer up to the maximum.
# Leaves it in _BASHUNIT_MATH_COUNT_OUT.
# Arguments: $1 - value, $2 - the setting name to quote in the error, $3 - maximum (optional),
#            $4 - a word that the setting takes as well (optional)
##
function bashunit::main::require_non_negative_int_or_exit() {
  local max=${3:-$_BASHUNIT_MATH_MAX_COUNT} limit=""
  if bashunit::math::count_to_slot "$1" "$max"; then
    return 0
  fi
  case "$1" in
  '' | *[!0-9]*) ;;
  *) limit=" up to $max" ;;
  esac
  limit="$limit${4:+ or $4}"
  bashunit::main::abort_argument_error "%sError: %s must be a non-negative integer%s, got '%s'.%s\n" \
    "${_BASHUNIT_COLOR_FAILED}" "$2" "$limit" "$1" "${_BASHUNIT_COLOR_DEFAULT}"
}

# Validates a number setting and removes its leading zeros. An empty one keeps its default.
# Arguments: $1 - variable, $2 - its option (optional), $3 - minimum (default: 0),
#            $4 - maximum (optional)
function bashunit::main::normalize_number_setting_or_exit() {
  local value=${!1:-} name="$1${2:+ ($2)}" min=${3:-0}
  [ -n "$value" ] || return 0
  bashunit::main::require_non_negative_int_or_exit "$value" "$name" "${4:-}"
  if [ "$_BASHUNIT_MATH_COUNT_OUT" -lt "$min" ]; then
    bashunit::main::abort_argument_error "%sError: %s must be at least %s, got '%s'.%s\n" \
      "${_BASHUNIT_COLOR_FAILED}" "$name" "$min" "$value" "${_BASHUNIT_COLOR_DEFAULT}"
  fi
  eval "$1=\$_BASHUNIT_MATH_COUNT_OUT"
}

# Arguments: $1 - value
function bashunit::main::require_baseline_tolerance_or_exit() {
  if ! bashunit::math::is_unsigned_decimal "$1"; then
    bashunit::main::abort_argument_error \
      "%sError: BASHUNIT_BENCH_BASELINE_TOLERANCE (--baseline-tolerance) must be a percentage such as 10 or 2.5, \
got '%s'.%s\n" "${_BASHUNIT_COLOR_FAILED}" "$1" "${_BASHUNIT_COLOR_DEFAULT}"
  fi
}

# A folder as the path of a report mostly means that the file name is missing.
# Arguments are the path and setting name.
function bashunit::main::report_path_is_a_directory() {
  bashunit::main::abort_argument_error "%sError: %s is a directory, not a file: '%s'.%s\n" \
    "$_BASHUNIT_COLOR_FAILED" "$2" "$1" "$_BASHUNIT_COLOR_DEFAULT"
}


# Env flags split file arguments at the first space. When the complete value
# names a readable file, explain the split and point to BASHUNIT_BOOTSTRAP,
# which preserves spaces. Arguments are the split file, the complete value and the
# setting that names the file, if it was not an option.
function bashunit::main::report_unreadable_bootstrap() {
  local boot_file=$1
  local raw=$2

  # Each reason has its own message.
  local diagnostic
  diagnostic=$(
    if [ ! -e "$boot_file" ]; then
      printf "%sError: the bootstrap file does not exist: '%s'.%s\n" \
        "$_BASHUNIT_COLOR_FAILED" "$boot_file" "$_BASHUNIT_COLOR_DEFAULT"
    elif [ -d "$boot_file" ]; then
      printf "%sError: the bootstrap path is a directory, not a file: '%s'.%s\n" \
        "$_BASHUNIT_COLOR_FAILED" "$boot_file" "$_BASHUNIT_COLOR_DEFAULT"
    elif [ ! -f "$boot_file" ]; then
      # Such as a pipe or a terminal.
      printf "%sError: the bootstrap path is not a regular file: '%s'.%s\n" \
        "$_BASHUNIT_COLOR_FAILED" "$boot_file" "$_BASHUNIT_COLOR_DEFAULT"
    else
      printf "%sError: cannot read the bootstrap file: '%s'.%s\n" \
        "$_BASHUNIT_COLOR_FAILED" "$boot_file" "$_BASHUNIT_COLOR_DEFAULT"
    fi

    if [ "$raw" != "$boot_file" ] && [ -r "$raw" ]; then
      printf "%s--env splits its value on the first space to pass bootstrap arguments,%s\n" \
        "$_BASHUNIT_COLOR_FAINT" "$_BASHUNIT_COLOR_DEFAULT"
      local advice="Set BASHUNIT_BOOTSTRAP='$raw' instead."
      # It does not read that setting.
      if [ "$_SUBCOMMAND" = assert ]; then
        advice="Use a path without a space, such as a link to '$raw'."
      fi
      printf "%sso a path containing one cannot be used. %s%s\n" \
        "$_BASHUNIT_COLOR_FAINT" "$advice" "$_BASHUNIT_COLOR_DEFAULT"
    fi
    if [ -n "${3:-}" ]; then
      printf "%sThe path comes from %s.%s\n" "$_BASHUNIT_COLOR_FAINT" "$3" "$_BASHUNIT_COLOR_DEFAULT"
    fi
  )
  bashunit::main::abort_argument_error '%s\n' "$diagnostic"
}

# Only the default bootstrap file may be missing.
function bashunit::main::require_bootstrap_setting_or_exit() {
  local file=${BASHUNIT_BOOTSTRAP:-}
  # /dev/null is the way to run without the default file.
  if [ -z "$file" ] || [ "$file" = /dev/null ]; then
    return 0
  fi
  if [ -f "$file" ] && [ -r "$file" ]; then
    # A nested run in another folder inherits a relative path from .env or .bashunitrc.
    export _BASHUNIT_BOOTSTRAP_OF_OUTER_RUN=$file
    return 0
  fi
  if [ ! -e "$file" ] && { [ "$file" = "$_BASHUNIT_DEFAULT_BOOTSTRAP" ] ||
    [ "$file" = "${_BASHUNIT_BOOTSTRAP_OF_OUTER_RUN:-}" ]; }; then
    return 0
  fi
  bashunit::main::report_unreadable_bootstrap "$file" "$file" BASHUNIT_BOOTSTRAP
}


# Refuses a path that does not exist. One without tests is a valid empty run. Not in
# validate_config_or_exit, which runs before the paths are known.
# Argument is the path as typed.
function bashunit::main::require_existing_path_or_exit() {
  local path=$1

  # With a `*`, it is a pattern without a match, which gives an empty run. The same test as in
  # find_files_recursive.
  case "$path" in
  *"*"*) return 0 ;;
  esac

  # -e, because a folder is fine too.
  [ -e "$path" ] && return 0

  local closest end="." subcommands=""
  if [ "${path%/}" = "${BASHUNIT_DEFAULT_PATH:-tests}" ]; then
    end=". 'bashunit init' creates it with an example."
  else
    if [ "$_SUBCOMMAND_IS_EXPLICIT" = false ]; then
      subcommands=$'test\nbench\ndoc\ninit\nupgrade\nassert\nwatch'
    fi
    closest=$(bashunit::suggest::closest_path "$path" "$subcommands")
    [ -z "$closest" ] || end=", did you mean '$closest'?"
  fi
  bashunit::main::abort_argument_error "%sError: no such path: '%s'%s%s\n" \
    "${_BASHUNIT_COLOR_FAILED}" "$path" "$end" "${_BASHUNIT_COLOR_DEFAULT}"
}


# Whether an option of `test` takes the next argument as its value. `watch` has to tell it from
# a path. tests/unit/main/option_values_test.sh compares the list with the parser.
#
# Arguments: $1 - the option as typed
# Returns: 0 when it takes a value, 1 otherwise
function bashunit::main::option_takes_value() {
  case "$1" in
  -e | --env | --boot | -f | --filter | --id | --exclude-filter | \
    --tag | --exclude-tag | --sandbox-allow | --output | --list-format | \
    -j | --jobs | -r | --retry | --repeat | --test-timeout | --order-by | \
    --seed | --shard | --suite | --coverage-min | --coverage-paths | \
    --coverage-exclude | --coverage-diff | --log-junit | --log-gha | \
    --gha-annotations | --report-html | --report-json | --report-junit | \
    --report-md | --report-tap)
    return 0
    ;;
  esac
  return 1
}

# The options with a value that only `bench` has.
function bashunit::main::bench_option_takes_value() {
  case "$1" in
  --baseline | --baseline-tolerance | --baseline-update) return 0 ;;
  esac
  return 1
}

_BASHUNIT_MAIN_ARGUMENTS_OUT=()

# Writes the arguments of `test` or `bench` into the slot, with `--filter=login` as two
# of them. An optional value stays where it is: an argument of its own could be a path.
function bashunit::main::split_option_values() {
  _BASHUNIT_MAIN_ARGUMENTS_OUT=()
  local count=0 name
  while [ $# -gt 0 ]; do
    name=${1%%=*}
    case "$1" in
    --*=*)
      if bashunit::main::option_takes_value "$name" || bashunit::main::bench_option_takes_value "$name"; then
        _BASHUNIT_MAIN_ARGUMENTS_OUT[count]=$name
        _BASHUNIT_MAIN_ARGUMENTS_OUT[count + 1]=${1#*=}
        count=$((count + 2))
        shift
        continue
      fi
      ;;
    esac
    # The next argument is the value of this one, whatever it looks like.
    if [ $# -gt 1 ] && bashunit::main::option_takes_value "$1"; then
      _BASHUNIT_MAIN_ARGUMENTS_OUT[count]=$1
      count=$((count + 1))
      shift
    fi
    _BASHUNIT_MAIN_ARGUMENTS_OUT[count]=$1
    count=$((count + 1))
    shift
  done
}

# Refuses a shell script as the path of a report. Without a value, the option takes the next
# argument, and the report would overwrite a test. Arguments are path and setting.
function bashunit::main::refuse_shell_script_or_exit() {
  # Drop an inline filter (`a_test.sh::test_name`, `a_test.sh:12`) first.
  local script=${1%%::*}
  case "$script" in
  *:*)
    case "${script##*:}" in
    '' | *[!0-9]*) ;;
    *) script=${script%:*} ;;
    esac
    ;;
  esac
  case "$script" in
  *.sh | *.bash)
    if [ -f "$script" ]; then
      bashunit::main::abort_argument_error "%sError: %s needs a report file, got the shell script '%s'.%s\n" \
        "$_BASHUNIT_COLOR_FAILED" "$2" "$1" "$_BASHUNIT_COLOR_DEFAULT"
    fi
    ;;
  esac
}

function bashunit::main::require_writable_path_or_exit() {
  bashunit::main::refuse_shell_script_or_exit "$1" "$2"
  local path=$1
  local parent=${1%/*}
  [ "$parent" = "$1" ] && parent="."
  [ -z "$parent" ] && parent="/"

  # A folder is there and writable as well.
  if [ -d "$path" ]; then
    bashunit::main::report_path_is_a_directory "$path" "$2"
  fi

  if [ -e "$path" ]; then
    [ -w "$path" ] && return 0
  elif [ -d "$parent" ] && [ -w "$parent" ]; then
    return 0
  fi

  bashunit::main::abort_argument_error "%sError: %s cannot be written: '%s'.%s\n" \
    "${_BASHUNIT_COLOR_FAILED}" "$2" "$path" "${_BASHUNIT_COLOR_DEFAULT}"
}

# Writers may create missing ancestors, but cannot create a directory through a regular file.
function bashunit::main::require_creatable_path_or_exit() {
  bashunit::main::refuse_shell_script_or_exit "$1" "$2"
  local path=$1
  if [ "${3:-file}" = file ] && [ -f "$path" ] && [ -w "$path" ]; then
    return 0
  fi
  local ancestor=$1
  while [ -n "$ancestor" ] && [ ! -e "$ancestor" ]; do
    case "$ancestor" in
      */*) ancestor=${ancestor%/*} ;;
      *) ancestor="." ;;
    esac
  done
  [ -z "$ancestor" ] && ancestor="/"

  if [ -d "$path" ] && [ "${3:-file}" != directory ]; then
    bashunit::main::report_path_is_a_directory "$path" "$2"
  fi

  if [ -d "$ancestor" ] && [ -w "$ancestor" ] &&
    { [ ! -e "$path" ] || [ -w "$path" ]; }; then
    return 0
  fi

  bashunit::main::abort_argument_error "%sError: %s cannot be written: '%s'.%s\n" \
    "${_BASHUNIT_COLOR_FAILED}" "$2" "$path" "${_BASHUNIT_COLOR_DEFAULT}"
}

# Any other value would count as false.
function bashunit::main::validate_boolean_settings_or_exit() {
  local IFS=$' \t\n' name setting
  for name in $_BASHUNIT_BOOLEAN_SETTINGS; do
    setting=BASHUNIT_$name
    case "${!setting:-}" in
    '' | true | false) ;;
    *)
      bashunit::main::abort_argument_error "%sError: %s must be true or false, got '%s'.%s\n" \
        "${_BASHUNIT_COLOR_FAILED}" "$setting" "${!setting}" "${_BASHUNIT_COLOR_DEFAULT}"
      ;;
    esac
  done
  case "${BASHUNIT_SHOW_EXECUTION_TIME:-}" in
  '' | true | false | auto) ;;
  *)
    bashunit::main::abort_argument_error \
      "%sError: BASHUNIT_SHOW_EXECUTION_TIME must be true, false or auto, got '%s'.%s\n" \
      "${_BASHUNIT_COLOR_FAILED}" "$BASHUNIT_SHOW_EXECUTION_TIME" "${_BASHUNIT_COLOR_DEFAULT}"
    ;;
  esac
}

# "auto" is the number of cores. A sequential run does not need it, so it starts no program.
function bashunit::main::normalize_jobs_setting_or_exit() {
  if [ "${BASHUNIT_PARALLEL_JOBS:-}" = auto ]; then
    bashunit::env::is_parallel_run_enabled || return 0
    BASHUNIT_PARALLEL_JOBS=$(bashunit::check_os::nproc)
  fi
  bashunit::main::require_non_negative_int_or_exit "${BASHUNIT_PARALLEL_JOBS:-0}" \
    "BASHUNIT_PARALLEL_JOBS (--jobs)" "" auto
  BASHUNIT_PARALLEL_JOBS=$_BASHUNIT_MATH_COUNT_OUT
}

function bashunit::main::validate_number_settings_or_exit() {
  bashunit::main::normalize_jobs_setting_or_exit
  bashunit::main::normalize_number_setting_or_exit BASHUNIT_RETRY --retry
  bashunit::main::normalize_number_setting_or_exit BASHUNIT_TEST_TIMEOUT --test-timeout
  bashunit::main::normalize_number_setting_or_exit BASHUNIT_REPEAT --repeat 1
  bashunit::main::normalize_number_setting_or_exit BASHUNIT_COVERAGE_MIN --coverage-min
  bashunit::main::normalize_number_setting_or_exit BASHUNIT_COVERAGE_THRESHOLD_LOW
  bashunit::main::normalize_number_setting_or_exit BASHUNIT_COVERAGE_THRESHOLD_HIGH
  bashunit::main::normalize_number_setting_or_exit BASHUNIT_PROFILE_COUNT "" 1
  bashunit::main::normalize_number_setting_or_exit BASHUNIT_SEED --seed 0 "$_BASHUNIT_MAIN_MAX_SEED"

  # These can also come without --shard.
  if ! bashunit::env::is_shard_enabled; then
    if [ -n "${BASHUNIT_SHARD_INDEX:-}${BASHUNIT_SHARD_TOTAL:-}" ]; then
      bashunit::main::abort_argument_error \
        "%sError: BASHUNIT_SHARD_INDEX and BASHUNIT_SHARD_TOTAL need each other, got '%s' and '%s'.%s\n" \
        "${_BASHUNIT_COLOR_FAILED}" "${BASHUNIT_SHARD_INDEX:-}" "${BASHUNIT_SHARD_TOTAL:-}" \
        "${_BASHUNIT_COLOR_DEFAULT}"
    fi
    return 0
  fi
  bashunit::main::normalize_number_setting_or_exit BASHUNIT_SHARD_INDEX
  bashunit::main::normalize_number_setting_or_exit BASHUNIT_SHARD_TOTAL
  if [ "$BASHUNIT_SHARD_INDEX" -lt 1 ] || [ "$BASHUNIT_SHARD_INDEX" -gt "$BASHUNIT_SHARD_TOTAL" ]; then
    bashunit::main::abort_argument_error \
      "%sError: BASHUNIT_SHARD_INDEX/BASHUNIT_SHARD_TOTAL must satisfy 1 <= index <= total, got '%s/%s'.%s\n" \
      "${_BASHUNIT_COLOR_FAILED}" "$BASHUNIT_SHARD_INDEX" "$BASHUNIT_SHARD_TOTAL" "${_BASHUNIT_COLOR_DEFAULT}"
  fi
}

# Without a common commit, git cannot say what changed since the ref, and nothing would count
# as changed.
# Arguments: $1 - the option, $2 - the ref
function bashunit::main::require_common_commit_or_exit() {
  if ! bashunit::helper::git_has_common_commit "$2"; then
    bashunit::main::abort_argument_error "%sError: %s needs a common commit of '%s' and HEAD, and there is none. \
On a shallow clone, fetch more of the history (git fetch --unshallow).%s\n" \
      "${_BASHUNIT_COLOR_FAILED}" "$1" "$2" "${_BASHUNIT_COLOR_DEFAULT}"
  fi
}

function bashunit::main::validate_git_refs_or_exit() {
  # Without this check, nothing would count as changed.
  if bashunit::env::is_changed_enabled; then
    if ! bashunit::helper::git_is_repo; then
      bashunit::main::abort_argument_error "%sError: --changed needs a git work tree; '%s' is not inside one.%s\n" \
        "${_BASHUNIT_COLOR_FAILED}" "$PWD" "${_BASHUNIT_COLOR_DEFAULT}"
    fi
    local _changed_ref
    _changed_ref="$(bashunit::helper::git_changed_ref)"
    if ! bashunit::helper::git_ref_exists "$_changed_ref"; then
      bashunit::main::abort_argument_error "%sError: --changed cannot resolve the git ref '%s'.%s\n" \
        "${_BASHUNIT_COLOR_FAILED}" "$_changed_ref" "${_BASHUNIT_COLOR_DEFAULT}"
    fi
    bashunit::main::require_common_commit_or_exit --changed "$_changed_ref"
  fi

  # A shallow clone in CI does not have the ref. Then no line would count as changed, and the
  # coverage be 100%.
  if [ -n "${BASHUNIT_COVERAGE_DIFF:-}" ]; then
    if ! bashunit::dependencies::has_git; then
      bashunit::main::abort_argument_error "%sError: --coverage-diff needs git, which was not found.%s\n" \
        "${_BASHUNIT_COLOR_FAILED}" "${_BASHUNIT_COLOR_DEFAULT}"
    fi
    if ! bashunit::helper::git_is_repo; then
      bashunit::main::abort_argument_error \
        "%sError: --coverage-diff needs a git repository; '%s' is not inside one.%s\n" \
        "${_BASHUNIT_COLOR_FAILED}" "$(pwd)" "${_BASHUNIT_COLOR_DEFAULT}"
    fi
    if ! bashunit::helper::git_ref_exists "${BASHUNIT_COVERAGE_DIFF}"; then
      bashunit::main::abort_argument_error "%sError: --coverage-diff base '%s' does not resolve to a commit. \
On a shallow clone, fetch it first (git fetch --depth=... origin %s).%s\n" \
        "${_BASHUNIT_COLOR_FAILED}" "${BASHUNIT_COVERAGE_DIFF}" \
        "${BASHUNIT_COVERAGE_DIFF}" "${_BASHUNIT_COLOR_DEFAULT}"
    fi
    bashunit::main::require_common_commit_or_exit --coverage-diff "$BASHUNIT_COVERAGE_DIFF"
  fi
}

# Behind the options, so that settings from the environment are checked too.
function bashunit::main::validate_config_or_exit() {
  bashunit::main::validate_boolean_settings_or_exit
  bashunit::main::validate_number_settings_or_exit
  bashunit::main::require_bootstrap_setting_or_exit
  bashunit::main::validate_git_refs_or_exit

  local _report_var _report_path
  for _report_var in BASHUNIT_LOG_JUNIT BASHUNIT_LOG_GHA BASHUNIT_REPORT_HTML \
    BASHUNIT_REPORT_TAP BASHUNIT_REPORT_JSON BASHUNIT_REPORT_MD; do
    _report_path=${!_report_var:-}
    if [ -n "$_report_path" ]; then
      bashunit::main::require_writable_path_or_exit "$_report_path" "$_report_var"
    fi
  done

  # The writer creates the folder, so only the first one that exists has to be writable.
  if [ -n "${BASHUNIT_COVERAGE_REPORT_COBERTURA:-}" ]; then
    bashunit::main::require_creatable_path_or_exit \
      "$BASHUNIT_COVERAGE_REPORT_COBERTURA" "BASHUNIT_COVERAGE_REPORT_COBERTURA"
  fi

  if bashunit::env::is_coverage_enabled || [ "${_bashunit_coverage_opt_set:-false}" = true ]; then
    if [ -n "${BASHUNIT_COVERAGE_REPORT:-}" ]; then
      bashunit::main::require_creatable_path_or_exit \
        "$BASHUNIT_COVERAGE_REPORT" "BASHUNIT_COVERAGE_REPORT (--coverage-report)"
    fi
    if [ -n "${BASHUNIT_COVERAGE_REPORT_HTML:-}" ]; then
      bashunit::main::require_creatable_path_or_exit \
        "$BASHUNIT_COVERAGE_REPORT_HTML" "BASHUNIT_COVERAGE_REPORT_HTML (--coverage-report-html)" directory
    fi
  fi

  # Below, each name has to be a known one. With a typo, the default would be used in silence.
  case "${BASHUNIT_OUTPUT_FORMAT:-}" in
  '' | text | tap | json | junit) ;;
  *)
    bashunit::main::abort_argument_error \
      "%sError: unsupported output format '%s' for --output. Supported: text, tap, json, junit.%s\n" \
      "${_BASHUNIT_COLOR_FAILED}" "${BASHUNIT_OUTPUT_FORMAT}" "${_BASHUNIT_COLOR_DEFAULT}"
    ;;
  esac

  # With a typo, the tests could not find a command and nobody would know why.
  case "${BASHUNIT_SANDBOX_ALLOW:-}" in
  '') ;;
  *[!A-Za-z0-9_.+,-]*)
    bashunit::main::abort_argument_error \
      "%sError: invalid --sandbox-allow value '%s'. Expected a comma-separated list of commands.%s\n" \
      "${_BASHUNIT_COLOR_FAILED}" "${BASHUNIT_SANDBOX_ALLOW}" "${_BASHUNIT_COLOR_DEFAULT}"
    ;;
  esac

  case "${BASHUNIT_GHA_ANNOTATIONS:-auto}" in
  auto | always | never) ;;
  *)
    bashunit::main::abort_argument_error \
      "%sError: unsupported mode '%s' for --gha-annotations. Supported: auto, always, never.%s\n" \
      "${_BASHUNIT_COLOR_FAILED}" "${BASHUNIT_GHA_ANNOTATIONS}" "${_BASHUNIT_COLOR_DEFAULT}"
    ;;
  esac

  case "${BASHUNIT_ORDER_BY:-defined}" in
  defined | defects | random) ;;
  *)
    bashunit::main::abort_argument_error \
      "%sError: unsupported order '%s' for --order-by. Supported: defined, defects, random.%s\n" \
      "${_BASHUNIT_COLOR_FAILED}" "${BASHUNIT_ORDER_BY}" "${_BASHUNIT_COLOR_DEFAULT}"
    ;;
  esac

  case "${BASHUNIT_LIST_FORMAT:-}" in
  text | json) ;;
  *)
    bashunit::main::abort_argument_error \
      "%sError: unsupported list format '%s' for --list-format. Supported: text, json.%s\n" \
      "${_BASHUNIT_COLOR_FAILED}" "${BASHUNIT_LIST_FORMAT}" "${_BASHUNIT_COLOR_DEFAULT}"
    ;;
  esac
}

# The settings of bench. After parsing, so that the environment variables are covered, too.
function bashunit::main::validate_bench_config_or_exit() {
  bashunit::main::validate_boolean_settings_or_exit
  bashunit::main::require_bootstrap_setting_or_exit
  bashunit::main::require_baseline_tolerance_or_exit "${BASHUNIT_BENCH_BASELINE_TOLERANCE:-10}"

  # The writable variant, not the creatable one: these writers do not create their directory.
  local setting
  for setting in BASHUNIT_BENCH_BASELINE_UPDATE BASHUNIT_BENCH_REPORT_JSON BASHUNIT_BENCH_REPORT_JUNIT; do
    if [ -n "${!setting:-}" ]; then
      bashunit::main::require_writable_path_or_exit "${!setting}" "$setting"
    fi
  done
}

# Validate comma-separated tag expressions with && terms and optional !.
# Empty terms such as a&&, && or ! cannot match and must fail explicitly.
# Argument is the raw --tag value.
function bashunit::main::require_valid_tag_expression_or_exit() {
  local value=$1
  local IFS=','
  local expression
  for expression in $value; do
    local rest="$expression"
    local term more=true
    # As in bashunit::helper::tag_expression_matches: `a&&` ends with an empty term.
    while [ "$more" = true ]; do
      case "$rest" in
      *"&&"*)
        term="${rest%%&&*}"
        rest="${rest#*&&}"
        ;;
      *)
        term="$rest"
        rest=""
        more=false
        ;;
      esac
      term="${term#"${term%%[![:space:]]*}"}"
      term="${term%"${term##*[![:space:]]}"}"
      case "$term" in
      '!'*)
        term="${term#!}"
        term="${term#"${term%%[![:space:]]*}"}"
        ;;
      esac
      if [ -z "$term" ]; then
        bashunit::main::abort_argument_error "%sError: invalid tag expression '%s' for --tag. \
Use 'a', 'a&&b', '!a' or 'a&&!b'.%s\n" \
          "${_BASHUNIT_COLOR_FAILED}" "$expression" "${_BASHUNIT_COLOR_DEFAULT}"
      fi
    done
  done
}

##
# Validates a `--shard <index>/<total>` spec and exports the parts, or prints an
# error and exits non-zero. Requires numeric index/total with 1 <= index <= total.
##
function bashunit::main::set_shard_or_exit() {
  local spec=$1
  local index total
  case "$spec" in
  */*)
    index="${spec%%/*}"
    total="${spec##*/}"
    ;;
  *)
    index=""
    total=""
    ;;
  esac
  if bashunit::math::count_to_slot "$index"; then index=$_BASHUNIT_MATH_COUNT_OUT; else index=0; fi
  if bashunit::math::count_to_slot "$total"; then total=$_BASHUNIT_MATH_COUNT_OUT; else total=0; fi

  if [ "$index" -lt 1 ] || [ "$index" -gt "$total" ]; then
    bashunit::main::abort_argument_error \
      "%sError: --shard must be <index>/<total> with 1 <= index <= total (e.g. 1/4), got '%s'.%s\n" \
      "${_BASHUNIT_COLOR_FAILED}" "$spec" "${_BASHUNIT_COLOR_DEFAULT}"
  fi

  BASHUNIT_SHARD_INDEX="$index"
  export -n BASHUNIT_SHARD_INDEX
  BASHUNIT_SHARD_TOTAL="$total"
  export -n BASHUNIT_SHARD_TOTAL
}
