#!/usr/bin/env bash

# What a test was doing when its time ran out.

_BASHUNIT_RUNNER_STOPPED_COMMAND=""

# Writes the command, and a line for each function call, into the file that marks the
# timeout. Runs in the TERM trap of the test, which can have mocked every command.
function bashunit::runner::note_stopped_command() {
  local file=${_BASHUNIT_RUNNER_TIMEOUT_MARKER_FILE:-} i
  if [ ! -f "$file" ] || [ -s "$file" ]; then
    return 0
  fi
  # On Bash 3, the search for the end of the line takes long in a long text.
  local command=${_BASHUNIT_RUNNER_STOPPED_COMMAND:0:400}
  {
    builtin printf '%s\n' "${command%%$'\n'*}"
    for ((i = 1; i < ${#FUNCNAME[@]}; i++)); do
      builtin printf '%s %s %s\n' "${BASH_LINENO[i - 1]}" "${FUNCNAME[i]}" "${BASH_SOURCE[i]}"
    done
  } >"$file"
}

_BASHUNIT_RUNNER_STOPPED_COMMAND_OUT=""
_BASHUNIT_RUNNER_STOPPED_LOCATION_OUT=""

# Reads the file of note_stopped_command into the slots: the command, and the line of the
# test or of a function that it called.
# Arguments: $1 - the file
function bashunit::runner::read_stopped_command() {
  _BASHUNIT_RUNNER_STOPPED_COMMAND_OUT=""
  _BASHUNIT_RUNNER_STOPPED_LOCATION_OUT=""
  local command="" own="" function="" function_file="" call="" line name file
  {
    IFS= read -r command || return 0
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
        function=$name function_file=$file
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
  else
    _BASHUNIT_RUNNER_STOPPED_LOCATION_OUT=$call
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
