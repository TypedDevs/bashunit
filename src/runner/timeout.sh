#!/usr/bin/env bash

# What a test was doing when its time ran out, or when a command that failed ended it.

_BASHUNIT_RUNNER_STOPPED_COMMAND=""

# Runs in the TERM trap of the test.
function bashunit::runner::note_stopped_command() {
  local file=${_BASHUNIT_RUNNER_TIMEOUT_MARKER_FILE:-}
  if [ -f "$file" ] && [ ! -s "$file" ]; then
    bashunit::runner::write_stopped_command "$file"
  fi
}

# Runs in the ERR trap of the test, and notes the command that ends it. A failure in a subshell
# ends that one only, and nothing ends the test without errexit.
function bashunit::runner::note_failure() {
  case "$-" in *e*) ;; *) return 0 ;; esac
  if [ "$BASH_SUBSHELL" = "$_BASHUNIT_STATE_TEST_DEPTH" ] && [ -n "$_BASHUNIT_STATE_FAILURE_MARKER" ]; then
    _BASHUNIT_RUNNER_STOPPED_COMMAND=$_BASHUNIT_FAILED
    bashunit::runner::write_stopped_command "$_BASHUNIT_STATE_FAILURE_MARKER.command"
  fi
}

# Writes the command, and a line for each function call, into a file. Called by a trap of the
# test, which can have mocked every command.
# Arguments: $1 - the file
function bashunit::runner::write_stopped_command() {
  # On Bash 3, the search for the end of the line takes long in a long text.
  local command=${_BASHUNIT_RUNNER_STOPPED_COMMAND:0:400} i
  {
    builtin printf '%s\n' "${command%%$'\n'*}"
    for ((i = 2; i < ${#FUNCNAME[@]}; i++)); do
      builtin printf '%s %s %s\n' "${BASH_LINENO[i - 1]}" "${FUNCNAME[i]}" "${BASH_SOURCE[i]}"
    done
  } 2>/dev/null >|"$1" || true
}

_BASHUNIT_RUNNER_STOPPED_COMMAND_OUT=""
_BASHUNIT_RUNNER_STOPPED_LOCATION_OUT=""

# Reads the file of write_stopped_command into the slots: the command, and the line of the
# test or of a function that it called.
# Arguments: $1 - the file, $2 - "failed" for a command that failed: Bash 4 knows its line
function bashunit::runner::read_stopped_command() {
  _BASHUNIT_RUNNER_STOPPED_COMMAND_OUT=""
  _BASHUNIT_RUNNER_STOPPED_LOCATION_OUT=""
  local command="" own="" function="" function_file="" function_line="" call="" line name file
  {
    IFS= read -r command || return 0
    [ "${2:-}" != failed ] || command=${command#* }
    while IFS=' ' read -r line name file; do
      case "$name" in
      bashunit::* | assert*)
        [ -z "$function" ] || break
        own=$name
        ;;
      *)
        # The line in front of a function is the one where it called the next.
        if [ -n "$function$own" ]; then
          call="$file:$line"
          break
        fi
        function=$name function_file=$file function_line=$line
        ;;
      esac
    done
  } <"$1"

  if [ -n "$own" ] && [ -z "$function" ]; then
    # Without a call, only bashunit itself was running.
    _BASHUNIT_RUNNER_STOPPED_COMMAND_OUT=${call:+$own}
    _BASHUNIT_RUNNER_STOPPED_LOCATION_OUT=$call
    return 0
  fi
  [ -n "$function" ] || return 0
  # Bash does not tell the command of a subshell. Then it is the one before it, or at the
  # start of a function the one of bashunit that called it.
  case "$command" in
  '"$fn_name"'* | '"$hook_name"'*) ;;
  *)
    bashunit::str::cut_to_slot "$command" 80
    _BASHUNIT_RUNNER_STOPPED_COMMAND_OUT=$_BASHUNIT_STR_CUT_OUT
    ;;
  esac
  if bashunit::runner::find_command_line "$function" "$function_file" "$command"; then
    _BASHUNIT_RUNNER_STOPPED_LOCATION_OUT="$function_file:$_BASHUNIT_RUNNER_COMMAND_LINE_OUT"
  elif [ "${2:-}" = failed ] && [ "${BASH_VERSINFO[0]}" -ge 4 ]; then
    _BASHUNIT_RUNNER_STOPPED_LOCATION_OUT="$function_file:$function_line"
  else
    _BASHUNIT_RUNNER_STOPPED_LOCATION_OUT=$call
  fi
}

# The same for a command that failed, with the number of commands in its pipeline in front.
# Bash does not name a pipeline or the call of a function that returned the status, but their
# line, so that line is shown. For an assertion of the project, it is the line of the test, as
# for those of bashunit.
# Arguments: $1 - the file
function bashunit::runner::read_failed_command() {
  _BASHUNIT_RUNNER_STOPPED_COMMAND_OUT=""
  _BASHUNIT_RUNNER_STOPPED_LOCATION_OUT=""
  local commands="" command="" line="" name="" file="" needed_version=0
  {
    IFS=' ' read -r commands command || return 0
    IFS=' ' read -r line name file || return 0
    case "$commands $command" in
    '1 return' | '1 return '* | '0 return' | '0 return '*)
      # An older Bash has forgotten the line by then, but not where the other functions are called.
      needed_version=404
      while [ "$name" != "${name#assert}" ]; do
        needed_version=300
        IFS=' ' read -r line name file || return 0
      done
      ;;
    '0 '* | '1 '*) ;;
    *) needed_version=500 ;;
    esac
  } <"$1"

  # The test itself returned it.
  [ "$name" != bashunit::runner::execute_test_body ] || return 0
  if [ "$needed_version" -eq 0 ]; then
    bashunit::runner::read_stopped_command "$1" failed
  elif [ "$((BASH_VERSINFO[0] * 100 + BASH_VERSINFO[1]))" -ge "$needed_version" ]; then
    bashunit::runner::source_line_to_slot "$file:$line"
    bashunit::str::cut_to_slot "$_BASHUNIT_RUNNER_SOURCE_LINE_OUT" 80
    _BASHUNIT_RUNNER_STOPPED_COMMAND_OUT=$_BASHUNIT_STR_CUT_OUT
    _BASHUNIT_RUNNER_STOPPED_LOCATION_OUT="$file:$line"
  fi
}

_BASHUNIT_RUNNER_COMMAND_LINE_OUT=""

# Writes the line of a command into the slot. A trap does not know it, so the command is
# searched, and only a single match counts.
# Arguments: $1 - the function that has it, or "source", $2 - its file, $3 - the command
function bashunit::runner::find_command_line() {
  _BASHUNIT_RUNNER_COMMAND_LINE_OUT=""
  [ -f "$2" ] && [ -n "$3" ] || return 1
  local start=1
  if [ "$1" != source ]; then
    bashunit::runner::function_location_to_slot "$1" "$2"
    start=${_BASHUNIT_RUNNER_FUNCTION_LOCATION_OUT##*:}
    case "$start" in '' | *[!0-9]*) return 1 ;; esac
  fi

  # A command over several lines is not in one of them, but its name is.
  local number=0 text end="" word=${3%% *} matches=0 word_matches=0 word_line=""
  while IFS= read -r text || [ -n "$text" ]; do
    number=$((number + 1))
    [ "$number" -ge "$start" ] || continue
    if [ "$number" -eq "$start" ] && [ "$1" != source ]; then
      end="${text%%[![:space:]]*}}"
      # The name of the function can have the one of the command.
      case "$text" in *[\;\&]*"}") end=$text ;; *) continue ;; esac
    fi
    case "${text#"${text%%[![:space:]]*}"}" in
    '#'*) ;;
    *"$3"*) matches=$((matches + 1)) _BASHUNIT_RUNNER_COMMAND_LINE_OUT=$number ;;
    *"$word"*) word_matches=$((word_matches + 1)) word_line=$number ;;
    esac
    if [ "$text" = "$end" ] && [ "$1" != source ]; then break; fi
  done <"$2"
  if [ "$matches" -eq 0 ] && [ "$word_matches" -eq 1 ]; then
    matches=1 _BASHUNIT_RUNNER_COMMAND_LINE_OUT=$word_line
  fi
  [ "$matches" -eq 1 ]
}

_BASHUNIT_RUNNER_STOPPED_OUTPUT_OUT=""

# Writes the output of a timed-out test into the slot, without the message that Bash prints
# about the command that was running: "Terminated", with ": 15" on macOS and, since Bash 5,
# many spaces and the command. It is the last line. For a command over several lines the
# message is longer and stays, because only its start is known.
# Arguments: $1 - the output
function bashunit::runner::drop_stop_message_to_slot() {
  local output=$1 word=$_BASHUNIT_RUNNER_TERMINATED_WORD last
  # The wrong use of an assertion starts with an empty line. Not `${output#...}`, which
  # takes minutes for a long text.
  case "$output" in $'\n'*) output=${output:1} ;; esac
  case "$output" in *$'\n') output=${output:0:${#output}-1} ;; esac
  _BASHUNIT_RUNNER_STOPPED_OUTPUT_OUT=$output

  last=$output
  [ "${#output}" -le 1000 ] || last=${output:${#output}-1000}
  last=${last##*$'\n'}
  case "$last" in
  "$word" | "$word: 15" | "$word    "* | "$word: 15    "*)
    output=${output:0:${#output}-${#last}}
    _BASHUNIT_RUNNER_STOPPED_OUTPUT_OUT=${output%$'\n'}
    ;;
  esac
}
