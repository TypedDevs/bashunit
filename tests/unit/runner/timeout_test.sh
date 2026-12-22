#!/usr/bin/env bash
set -euo pipefail

function set_up() {
  FILE="$(bashunit::temp_dir)/code.sh"
}

# The functions are on lines 2 to 4, 6, 8 to 17, 20 to 22 and 24 to 28.
function _write_code() {
  cat >"$FILE" <<'EOF'
# sleep 1
stopped_first() {
  sleep 1
}

stopped_one_line() { sleep 2; }

  function stopped_indented() {
    sleep 3 # {
    if true; then
      sleep 4; echo "${HOME}"
    fi
    curl --silent \
      localhost
    sleep 5
    sleep 5
  }
  # sleep 1, sleep 2, sleep 4

function stopped_last() {
  sleep 6
}

function stopped_wget() {
  # wget "$url" is slow
  wget   "$url"
  :
}
EOF
}

# @data_provider provide_commands
function test_the_line_of_a_command_is_the_only_one_in_its_function() {
  _write_code
  # shellcheck source=/dev/null
  source "$FILE"
  local status=0

  bashunit::runner::find_command_line "$2" "$FILE" "$3" || status=$?

  assert_same "$1" "$status:$_BASHUNIT_RUNNER_COMMAND_LINE_OUT"
}

function provide_commands() {
  bashunit::data_set 0:3 stopped_first "sleep 1"
  bashunit::data_set 0:6 stopped_one_line "sleep 2"
  bashunit::data_set 0:9 stopped_indented "sleep 3"
  bashunit::data_set 0:11 stopped_indented "sleep 4"
  bashunit::data_set 0:13 stopped_indented "curl --silent localhost"
  bashunit::data_set 1:16 stopped_indented "sleep 5"
  bashunit::data_set 0:21 stopped_last "sleep 6"
  bashunit::data_set 1: stopped_last "wget x"
  bashunit::data_set 0:26 stopped_wget 'wget "$url"'
  bashunit::data_set 0:21 source "sleep 6"
  bashunit::data_set 1: stopped_last ""
}

function test_no_line_is_known_without_the_file() {
  assert_general_error "$(bashunit::runner::find_command_line source "$FILE" "sleep 1")"
}

# Arguments: $@ - lines that note_stopped_command wrote
function _read_stopped() {
  printf '%s\n' "$@" >"$FILE"
  bashunit::runner::read_stopped_command "$FILE"
  STOPPED="$_BASHUNIT_RUNNER_STOPPED_COMMAND_OUT at $_BASHUNIT_RUNNER_STOPPED_LOCATION_OUT"
}

function test_a_stopped_assertion_is_named_with_the_line_that_calls_it() {
  _read_stopped 'output=$("$@")' '1 bashunit::exec::run src/exec.sh' '20 assert_exec src/exec.sh' \
    '7 check_server ./my helpers.sh' '9 test_server a_test.sh' '3 bashunit::runner::execute_test_body src/exec.sh'

  assert_same "assert_exec at ./my helpers.sh:7" "$STOPPED"
}

function test_a_command_with_an_unknown_line_gets_the_line_of_the_call() {
  _read_stopped 'sleep 9' '1 check_server ./gone.sh' '9 test_server a_test.sh' '3 bashunit::runner::run src/exec.sh'
  assert_same "sleep 9 at a_test.sh:9" "$STOPPED"

  _read_stopped 'sleep 9' '1 test_server ./gone.sh' '3 bashunit::runner::run src/exec.sh'
  assert_same "sleep 9 at " "$STOPPED"
}

function test_nothing_is_named_when_only_bashunit_was_running() {
  _read_stopped 'cat x' '1 bashunit::runner::run_tear_down src/hooks.sh' '3 bashunit::runner::run src/exec.sh'
  assert_same " at " "$STOPPED"

  : >"$FILE"
  bashunit::runner::read_stopped_command "$FILE"
  assert_empty "$_BASHUNIT_RUNNER_STOPPED_COMMAND_OUT$_BASHUNIT_RUNNER_STOPPED_LOCATION_OUT"
}

# Bash does not tell the command of a subshell, so it can be the one that called the test.
function test_the_call_of_the_test_is_not_named() {
  _write_code
  local code=$FILE command
  FILE="$FILE.note"
  # shellcheck source=/dev/null
  source "$code"

  for command in '"$fn_name" "$@" 2>&1' '"$hook_name"'; do
    _read_stopped "$command" "1 stopped_first $code" '3 bashunit::runner::run src/exec.sh'
    assert_same " at " "$STOPPED"
  done
}

# @data_provider provide_messages
function test_the_message_of_bash_about_the_stopped_command_is_left_out() {
  local _BASHUNIT_RUNNER_TERMINATED_WORD="Terminated"

  bashunit::runner::drop_stop_message_to_slot "$2"

  assert_same "$1" "$_BASHUNIT_RUNNER_STOPPED_OUTPUT_OUT"
}

function provide_messages() {
  bashunit::data_set "" "Terminated"
  bashunit::data_set "" "Terminated: 15"
  bashunit::data_set "one" $'one\nTerminated: 15             sleep 9 | cat\n'
  # A line that the test printed itself.
  bashunit::data_set $'Terminated\none' $'Terminated\none\nTerminated: 15'
  # A command over several lines. Without the first one, the others look like output.
  bashunit::data_set $'one\nTerminated    cat <<X\ntwo\nX' $'one\nTerminated    cat <<X\ntwo\nX'
  bashunit::data_set $'one' $'\none'
  bashunit::data_set $'one\nTerminated by the user' $'one\nTerminated by the user'
  bashunit::data_set "not Terminated: 15" "not Terminated: 15"
}

function test_a_long_command_is_cut() {
  _read_stopped "echo $(printf '%0200d' 1)" '1 test_server ./gone.sh'

  assert_same "echo $(printf '%075d' 0)… at " "$STOPPED"
}
