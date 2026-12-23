#!/usr/bin/env bash

# Mocks: replacing a command's behaviour, and the registry the runner empties after each file.

declare -a _BASHUNIT_MOCKED_FUNCTIONS=()
declare -a _BASHUNIT_MOCK_OUTPUT_COMMANDS=()
_BASHUNIT_MOCK_OUTPUT_NEXT=0

_BASHUNIT_DOUBLES_VARIABLE_OUT=""

# Writes the part for a command in the names of its variables into the slot. It has to
# differ for docker-compose and docker_compose, so every other character is its number.
function bashunit::doubles::variable_to_slot() {
  _BASHUNIT_DOUBLES_VARIABLE_OUT=$1
  case "$1" in *[!$_BASHUNIT_HELPER_NAME_CHARACTERS]*) ;; *) return 0 ;; esac

  local rest=$1 variable="" char number
  while [ -n "$rest" ]; do
    char=${rest:0:1}
    rest=${rest:1}
    case "$char" in
    [$_BASHUNIT_HELPER_NAME_CHARACTERS]) number="" ;;
    -) char="" number=_45_ ;;
    *)
      number=$(builtin printf '%d' "'$char")
      char="" number="_${number#-}_"
      ;;
    esac
    variable="$variable$char$number"
  done
  _BASHUNIT_DOUBLES_VARIABLE_OUT=$variable
}

# Brings back what a double has replaced. The recorded calls stay on disk, because other
# shells can still use the double: the tests of a file in a parallel run, or the next test
# after an unmock. They go with the other temporary files.
# Arguments: $1 - the command
# Returns: 1 when there is no double of it
function bashunit::doubles::remove() {
  local command=$1
  local i registered=false
  for i in "${!_BASHUNIT_MOCKED_FUNCTIONS[@]}"; do
    if [ "${_BASHUNIT_MOCKED_FUNCTIONS[$i]:-}" = "$command" ]; then
      builtin unset "_BASHUNIT_MOCKED_FUNCTIONS[$i]"
      registered=true
    fi
  done
  [ "$registered" = true ] || return 1

  local variable
  bashunit::doubles::variable_to_slot "$command"
  variable=$_BASHUNIT_DOUBLES_VARIABLE_OUT
  local original_var="_BASHUNIT_DOUBLE_${variable}_ORIGINAL"
  local exported_var="_BASHUNIT_DOUBLE_${variable}_EXPORTED"
  builtin unset -f "$command"
  if [ -n "${!original_var-}" ]; then
    # Not `builtin eval`, which ends a shell with errexit at a syntax error, even here.
    if ! eval "${!original_var}" 2>/dev/null; then
      printf "bashunit: the function '%s' is gone, Bash %s cannot read it again after its double\n" \
        "$command" "$BASH_VERSION" >&2
    elif [ "${!exported_var-}" = true ]; then
      export -f "${command?}"
    fi
  fi
  builtin unset "$original_var" "$exported_var" "_BASHUNIT_DOUBLE_${variable}_SAVED"

  for i in "${!_BASHUNIT_MOCK_OUTPUT_COMMANDS[@]}"; do
    if [ "${_BASHUNIT_MOCK_OUTPUT_COMMANDS[$i]}" = "$command" ]; then
      builtin unset "_BASHUNIT_MOCK_OUTPUT_${i}" "_BASHUNIT_MOCK_OUTPUT_COMMANDS[$i]"
    fi
  done
  builtin unset "_BASHUNIT_MOCK_${variable}_SEQUENCE_FILE" \
    "_BASHUNIT_SPY_${variable}_TIMES_FILE" "_BASHUNIT_SPY_${variable}_PARAMS_FILE"
}

function bashunit::unmock() {
  bashunit::doubles::remove "$1" || return 0
  # Sandbox commands must return to their blocking shim after the override ends.
  bashunit::sandbox::restore_shim "$1"
}

# The commands that make the doubles of a bootstrap file again.
_BASHUNIT_DOUBLES_OF_BOOTSTRAP=""

# Remembers the doubles that are there before the first test file.
function bashunit::doubles::remember_bootstrap() {
  _BASHUNIT_DOUBLES_OF_BOOTSTRAP=""
  local command code="" i variable name
  for command in ${_BASHUNIT_MOCKED_FUNCTIONS[@]+"${_BASHUNIT_MOCKED_FUNCTIONS[@]}"}; do
    bashunit::helper::is_function "$command" || continue
    bashunit::doubles::variable_to_slot "$command"
    variable=$_BASHUNIT_DOUBLES_VARIABLE_OUT
    for i in "${!_BASHUNIT_MOCK_OUTPUT_COMMANDS[@]}"; do
      if [ "${_BASHUNIT_MOCK_OUTPUT_COMMANDS[$i]}" = "$command" ]; then
        name="_BASHUNIT_MOCK_OUTPUT_${i}"
        code="$code
export $name=$(bashunit::str::print_quoted "${!name-}")
_BASHUNIT_MOCK_OUTPUT_COMMANDS[$i]=$(bashunit::str::print_quoted "$command")"
      fi
    done
    for name in "_BASHUNIT_MOCK_${variable}_SEQUENCE_FILE" \
      "_BASHUNIT_SPY_${variable}_TIMES_FILE" "_BASHUNIT_SPY_${variable}_PARAMS_FILE"; do
      [ -z "${!name-}" ] || code="$code
export $name=$(bashunit::str::print_quoted "${!name}")"
    done
    for name in "_BASHUNIT_DOUBLE_${variable}_ORIGINAL" "_BASHUNIT_DOUBLE_${variable}_EXPORTED" \
      "_BASHUNIT_DOUBLE_${variable}_SAVED"; do
      code="$code
$name=$(bashunit::str::print_quoted "${!name-}")"
    done
    code="$code
$(bashunit::helper::function_source "$command")
export -f $(bashunit::str::print_quoted "$command")
_BASHUNIT_MOCKED_FUNCTIONS[\${#_BASHUNIT_MOCKED_FUNCTIONS[@]}]=$(bashunit::str::print_quoted "$command")"
  done
  _BASHUNIT_DOUBLES_OF_BOOTSTRAP=$code
}

# Ends the doubles of a test file. Those of a bootstrap file are again as they were before.
function bashunit::doubles::end_test_file() {
  local command
  for command in ${_BASHUNIT_MOCKED_FUNCTIONS[@]+"${_BASHUNIT_MOCKED_FUNCTIONS[@]}"}; do
    bashunit::doubles::remove "$command" || true
  done
  _BASHUNIT_MOCKED_FUNCTIONS=()
  [ -z "$_BASHUNIT_DOUBLES_OF_BOOTSTRAP" ] || eval "$_BASHUNIT_DOUBLES_OF_BOOTSTRAP"
}

function bashunit::doubles::save_original() {
  local command=$1 variable
  bashunit::doubles::variable_to_slot "$command"
  variable=$_BASHUNIT_DOUBLES_VARIABLE_OUT
  local original_var="_BASHUNIT_DOUBLE_${variable}_ORIGINAL"
  local exported_var="_BASHUNIT_DOUBLE_${variable}_EXPORTED"
  local saved_var="_BASHUNIT_DOUBLE_${variable}_SAVED"
  if [ "${!saved_var-}" = true ]; then
    return 0
  fi
  local original="" original_exported=false declaration
  if bashunit::helper::is_function "$command"; then
    original="$(bashunit::helper::function_source "$command")"
    while IFS= read -r declaration; do
      if [ "${declaration##* }" = "$command" ]; then
        case "${declaration% *}" in *x*) original_exported=true ;; esac
        break
      fi
    done < <(declare -F)
  fi
  # Remember absence too, so repeated doubles keep the first original. Only in this shell:
  # another run that a test starts would take it for the original of its own double.
  export "$original_var=$original" "$exported_var=$original_exported" "$saved_var=true"
  export -n "${original_var?}" "${exported_var?}" "${saved_var?}"
}


# True when $1 is an exit code rather than a replacement implementation, i.e. a
# non-empty all-digits string. Shared by both doubles so they read the same
# convention, and so the value interpolated into `return $1` is provably
# numeric — that is what keeps the generated body free of shell syntax.
function bashunit::doubles::is_exit_code() {
  case "$1" in
  '' | *[!0-9]*) return 1 ;;
  esac
  return 0
}


# Reject whitespace and shell syntax before evaluating a double's definition.
# Keep legal Bash function-name punctuation such as foo-bar, a.b, x+y, a$b and a:b.
function bashunit::doubles::refuse_unusable_name() {
  local fn=$1 command=$2

  case "$command" in
  '')
    bashunit::assert::fail_with "" "$fn" "expects a command name, got" "nothing"
    return 0
    ;;
  '[' | break | builtin | continue | local | return | shift)
    # These act on the code that calls them, or a double uses them itself and would
    # call itself without end.
    bashunit::assert::fail_with "" "$command" \
      "is needed by bashunit itself and cannot be replaced with" "$fn"
    return 0
    ;;
  *[[:space:]\;\|\&\(\)\{\}\<\>\"\'\`]*)
    # Through fail_with, like an assertion: it labels the failure with the test
    # name and counts it, so the misuse is visible in a default run rather than
    # only under --strict.
    # $fn is the namespaced helper: a bare `mock` is `command not found`, so
    # advice built from the short name sends the reader nowhere. The
    # example names the command alone, which is true for all three callers --
    # spy takes only a name, and mock forwards the call's own arguments to the
    # replacement, so the name never carries them.
    bashunit::assert::fail_with "" "$command" \
      "is not a usable command name for $fn; name the command alone, as in" "$fn ls"
    return 0
    ;;
  esac

  return 1
}


_BASHUNIT_DOUBLES_GUARD_OUT=""

# Start of the body of a double. A double of one of these steps aside when bashunit
# itself calls it: its loops would never reach the end of their input, and a double
# for a whole file could hide failures. `builtin` in all of those calls is slower,
# three times for `read` on Bash 5. The first arm names the functions that run a
# command for an assertion, as in `assert_true read`, or an EXIT trap of the test.
function bashunit::doubles::internal_call_guard_to_slot() {
  _BASHUNIT_DOUBLES_GUARD_OUT=""
  case "$1" in
  : | cd | exit | export | printf | read | true | wait)
    _BASHUNIT_DOUBLES_GUARD_OUT='case "${FUNCNAME[1]-}" in
      bashunit::assert::_run_bool_subject | bashunit::run_command_or_eval | \
        bashunit::duration::measure_ms | bashunit::runner::end_test) ;;
      bashunit::* | assert_have_been_called*) builtin '"$1"' "$@"; return ;;
    esac;'
    ;;
  esac
}

function bashunit::mock() {
  local command=$1
  shift

  if bashunit::doubles::refuse_unusable_name "bashunit::mock" "$command"; then
    return 1
  fi

  bashunit::doubles::save_original "$command"
  bashunit::doubles::internal_call_guard_to_slot "$command"
  local guard=$_BASHUNIT_DOUBLES_GUARD_OUT
  if [ $# -eq 1 ] && bashunit::doubles::is_exit_code "$1"; then
    eval "function $command() { $guard return $1; }"
  elif [ $# -gt 0 ]; then
    eval "function $command() { $guard $* \"\$@\"; }"
  else
    # The text is data, kept in an exported variable so the double prints it
    # back instead of running its `$`, backticks and quotes as shell code.
    # Escaping it into the eval instead is quadratic on Bash 3.2.
    local output_var
    output_var="_BASHUNIT_MOCK_OUTPUT_${_BASHUNIT_MOCK_OUTPUT_NEXT}"
    _BASHUNIT_MOCK_OUTPUT_COMMANDS[_BASHUNIT_MOCK_OUTPUT_NEXT]=$command
    _BASHUNIT_MOCK_OUTPUT_NEXT=$((_BASHUNIT_MOCK_OUTPUT_NEXT + 1))
    export "$output_var=$($CAT)"
    eval "function $command() { $guard builtin printf '%s\\n' \"\$$output_var\"; }"
  fi

  export -f "${command?}"

  _BASHUNIT_MOCKED_FUNCTIONS=("${_BASHUNIT_MOCKED_FUNCTIONS[@]+"${_BASHUNIT_MOCKED_FUNCTIONS[@]}"}" "$command")
}


##
# Replaces a command with a sequence of answers: each call consumes the next
# entry, and the last entry repeats once the sequence is exhausted (so a loop
# that runs one iteration more than the test planned keeps the final answer
# rather than falling off a cliff).
#
# Entries follow the same convention as bashunit::mock -- an all-digits entry
# is an exit code, anything else is a body -- which is also what keeps the
# generated `return N` free of anything but a number.
#
# Defining a sequence over an existing spy keeps the recording: the generated
# body calls the same recorder the spy's does.
# Arguments: $1 - command, $@ - the answers, in order
##
function bashunit::mock_sequence() {
  local command=$1
  shift

  if bashunit::doubles::refuse_unusable_name "bashunit::mock_sequence" "$command"; then
    return 1
  fi

  if [ $# -eq 0 ]; then
    bashunit::assert::usage_error_detail "bashunit::mock_sequence" \
      "expects at least one answer after the command"
    return 2
  fi

  local variable
  bashunit::doubles::variable_to_slot "$command"
  variable=$_BASHUNIT_DOUBLES_VARIABLE_OUT

  local test_id="${BASHUNIT_CURRENT_TEST_ID:-global}"
  local step_file
  step_file=$(bashunit::temp_file "${test_id}_${variable}_sequence")
  builtin echo 1 >"$step_file"
  export "_BASHUNIT_MOCK_${variable}_SEQUENCE_FILE"="$step_file"

  local times_file_var="_BASHUNIT_SPY_${variable}_TIMES_FILE"
  local params_file_var="_BASHUNIT_SPY_${variable}_PARAMS_FILE"
  local record=""
  if [ -n "${!times_file_var-}" ]; then
    record="bashunit::doubles::record_call '${!params_file_var}' '${!times_file_var}' \"\$@\""
  fi

  local total=$#
  local index=0
  local arms=""
  local entry body
  for entry in "$@"; do
    index=$((index + 1))
    if bashunit::doubles::is_exit_code "$entry"; then
      body="return $entry"
    else
      body="$entry \"\$@\""
    fi
    # The last arm is the default one, which is what makes the final answer
    # repeat instead of the sequence running out.
    if [ "$index" -eq "$total" ]; then
      arms="$arms
    *) $body ;;"
    else
      arms="$arms
    $index) $body ;;"
    fi
  done

  bashunit::doubles::save_original "$command"
  bashunit::doubles::internal_call_guard_to_slot "$command"
  eval "function $command() {
    $_BASHUNIT_DOUBLES_GUARD_OUT
    $record
    local _step=1
    builtin read -r _step < '$step_file' 2>/dev/null || _step=1
    case \"\$_step\" in '' | *[!0-9]*) _step=1 ;; esac
    if [ \"\$_step\" -lt $total ]; then
      builtin echo \"\$((_step + 1))\" > '$step_file'
    fi
    case \"\$_step\" in$arms
    esac
  }"

  export -f "${command?}"
  # The recorder travels with the double: an exported spy that reaches an
  # external script (bash 4+) would otherwise call a function the child has
  # never heard of.
  export -f bashunit::doubles::record_call

  _BASHUNIT_MOCKED_FUNCTIONS=("${_BASHUNIT_MOCKED_FUNCTIONS[@]+"${_BASHUNIT_MOCKED_FUNCTIONS[@]}"}" "$command")
}
