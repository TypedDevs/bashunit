#!/usr/bin/env bash

# A subshell, such as the loop behind a pipe, loses its counters when it ends. So it leaves
# each result in a file for the shell of the test.

# Where the output of the running code goes: the file of a hook, or "test" in a test, which
# keeps its output open as descriptor 5. While a test file loads, only its stderr goes to
# the file.
_BASHUNIT_STATE_OUTPUT=""

# Whether what goes to a descriptor ends up in that output, and not in something that
# captures it. Compares descriptors: on macOS, a path and a descriptor of the same file
# are on different devices.
# Arguments: $1 - the descriptor
function bashunit::state::prints_to_output() {
  case "$_BASHUNIT_STATE_OUTPUT" in
  "") return 1 ;;
  test) bashunit::state::_are_the_same "/dev/fd/$1" /dev/fd/5 ;;
  *)
    # On Windows, no two descriptors of a device are the same.
    if [ "$_BASHUNIT_STATE_OUTPUT" = /dev/null ] && [ -c "/dev/fd/$1" ] && [ ! -t "$1" ]; then
      return 0
    fi
    bashunit::state::_are_the_same "/dev/fd/$1" /dev/fd/6 6<"$_BASHUNIT_STATE_OUTPUT"
    ;;
  esac
}

# On macOS, a descriptor cannot be found now and then while another process looks for its
# own, so a "no" only counts after several tries.
function bashunit::state::_are_the_same() {
  local _
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    [ "$1" -ef "$2" ] && return 0
  done
  return 1
}

# The file, and the depth of the shell that reads it.
_BASHUNIT_STATE_SUBSHELL_FILE=""
_BASHUNIT_STATE_SUBSHELL_DEPTH=0
_BASHUNIT_STATE_SUBSHELL_SEEN=0
# The first failure of an open bashunit::assert_once in a subshell.
_BASHUNIT_STATE_SUBSHELL_ONCE=""

# Makes this shell the one that reads the results of its subshells.
# Arguments: $1 - a file that is empty or does not exist
function bashunit::state::expect_subshells() {
  _BASHUNIT_STATE_SUBSHELL_FILE=$1
  _BASHUNIT_STATE_SUBSHELL_DEPTH=$BASH_SUBSHELL
  _BASHUNIT_STATE_SUBSHELL_SEEN=0
}

# Whether the test loses the results of this shell. Not when something captures its output,
# as in $(assert_same 1 2): this way a test looks at the text of a failure.
function bashunit::state::is_lost_in_subshell() {
  [ "$BASH_SUBSHELL" -gt "$_BASHUNIT_STATE_SUBSHELL_DEPTH" ] && [ -n "$_BASHUNIT_STATE_SUBSHELL_FILE" ] &&
    bashunit::state::prints_to_output 1
}

function bashunit::state::_ensure_subshell_file() {
  [ ! -f "$_BASHUNIT_STATE_SUBSHELL_FILE" ] || return 0
  # The test can have deleted the folder, or have an umask that takes away the right to read.
  (umask 077 && bashunit::env::ensure_run_output_dir && : >>"$_BASHUNIT_STATE_SUBSHELL_FILE") 2>/dev/null || true
}

# Leaves a result behind, if it would be lost. As one short line, because the system writes
# it in one piece, also when several background jobs do so at the same time.
# Arguments: $1 - what it is, see collect_from_subshells, $2 - its value, without line ends
function bashunit::state::leave_in_subshell() {
  bashunit::state::is_lost_in_subshell || return 0
  bashunit::state::_ensure_subshell_file
  { builtin printf '%s %s\n' "$1" "$2" >>"$_BASHUNIT_STATE_SUBSHELL_FILE"; } 2>/dev/null || true
}

# The same for a text of any length, which gets a file of its own. Without one, for example
# because the disk is full, the failure counts and its text is lost.
function bashunit::state::leave_text_in_subshell() {
  bashunit::state::is_lost_in_subshell || return 0
  bashunit::state::_ensure_subshell_file
  local file name=lost
  if file=$(umask 077 && "$MKTEMP" "$_BASHUNIT_STATE_SUBSHELL_FILE.XXXXXXX" 2>/dev/null) &&
    { builtin printf '%s' "$2" >|"$file"; } 2>/dev/null; then
    name=${file##*.}
  fi
  bashunit::state::leave_in_subshell "$1" "$name"
}

# Adds the results that are new since the last call.
function bashunit::state::collect_from_subshells() {
  local file=$_BASHUNIT_STATE_SUBSHELL_FILE
  # Not -r, which Windows answers from the umask of the test.
  if [ "$BASH_SUBSHELL" != "$_BASHUNIT_STATE_SUBSHELL_DEPTH" ] || [ ! -f "$file" ]; then
    return 0
  fi
  local kind value count=0 lost="The text of an assertion in a subshell could not be saved."
  while IFS=' ' read -r kind value; do
    count=$((count + 1))
    [ "$count" -gt "$_BASHUNIT_STATE_SUBSHELL_SEEN" ] || continue
    case "$kind" in
    passed) _BASHUNIT_ASSERTIONS_PASSED=$((_BASHUNIT_ASSERTIONS_PASSED + value)) ;;
    failed) _BASHUNIT_ASSERTIONS_FAILED=$((_BASHUNIT_ASSERTIONS_FAILED + value)) ;;
    skipped) _BASHUNIT_ASSERTIONS_SKIPPED=$((_BASHUNIT_ASSERTIONS_SKIPPED + value)) ;;
    incomplete) _BASHUNIT_ASSERTIONS_INCOMPLETE=$((_BASHUNIT_ASSERTIONS_INCOMPLETE + value)) ;;
    snapshot) _BASHUNIT_ASSERTIONS_SNAPSHOT=$((_BASHUNIT_ASSERTIONS_SNAPSHOT + value)) ;;
    line) _BASHUNIT_TEST_FAILURE_LINE=${_BASHUNIT_TEST_FAILURE_LINE:-$value} ;;
    output | once | skip | todo)
      case "$value$kind" in
      lostoutput) value=$'\x1e'"[failure]    $lost" ;;
      lostonce) value=$'\x1e'"$lost"$'\x1e\x1e' ;;
      lostskip | losttodo) value="" ;;
      *) value=$(<"$file.$value") ;;
      esac
      case "$kind" in
      output) _BASHUNIT_TEST_OUTPUT="$_BASHUNIT_TEST_OUTPUT$value" ;;
      once) _BASHUNIT_STATE_SUBSHELL_ONCE=${_BASHUNIT_STATE_SUBSHELL_ONCE:-$value} ;;
      skip) _BASHUNIT_TEST_SKIP_REASON=${_BASHUNIT_TEST_SKIP_REASON:-$value} ;;
      todo) _BASHUNIT_TEST_TODO_REASON=${_BASHUNIT_TEST_TODO_REASON:-$value} ;;
      esac
      ;;
    esac
  done <"$file"
  _BASHUNIT_STATE_SUBSHELL_SEEN=$count
}
