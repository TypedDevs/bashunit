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

# Arguments: $@ - lines that note_failure wrote
function _read_failed() {
  printf '%s\n' "$@" >"$FILE.note"
  bashunit::runner::read_failed_command "$FILE.note"
  FAILED="$_BASHUNIT_RUNNER_STOPPED_COMMAND_OUT at $_BASHUNIT_RUNNER_STOPPED_LOCATION_OUT"
}

function test_a_failed_command_is_named_with_its_line() {
  _write_code
  # shellcheck source=/dev/null
  source "$FILE"

  _read_failed '1 sleep 3' "8 stopped_indented $FILE" '3 test_failed a_test.sh'
  assert_same "sleep 3 at $FILE:9" "$FAILED"

  # The function has this command twice, and only Bash 4 knows which one it was.
  _read_failed '1 sleep 5' "16 stopped_indented $FILE" '3 test_failed a_test.sh'
  if [ "${BASH_VERSINFO[0]}" -ge 4 ]; then
    assert_same "sleep 5 at $FILE:16" "$FAILED"
  else
    assert_same "sleep 5 at a_test.sh:3" "$FAILED"
  fi
}

function test_a_function_that_returned_a_status_is_named_with_its_call() {
  _write_code

  local call="sleep 3 # { at $FILE:9"
  # An older Bash has forgotten the line of the call by then.
  if [ "$((BASH_VERSINFO[0] * 100 + BASH_VERSINFO[1]))" -lt 404 ]; then
    call=" at "
  fi

  _read_failed '1 return 2' "9 stopped_indented $FILE" '3 test_failed a_test.sh'
  assert_same "$call" "$FAILED"

  _read_failed '1 return' "9 stopped_indented $FILE" '3 test_failed a_test.sh'
  assert_same "$call" "$FAILED"
}

function test_an_assertion_of_the_project_is_named_with_its_call_in_the_test() {
  _write_code

  _read_failed '1 return 1' '3 assert_output ./helper.sh' '5 assert_success ./helper.sh' "9 test_failed $FILE" \
    '3 bashunit::runner::execute_test_body src/exec.sh'
  assert_same "sleep 3 # { at $FILE:9" "$FAILED"
}

function test_a_failed_command_with_the_word_return_is_named_itself() {
  _write_code
  # shellcheck source=/dev/null
  source "$FILE"

  _read_failed '1 curl --silent " return 1"' "13 stopped_indented $FILE" '3 test_failed a_test.sh'
  assert_same "curl --silent \" return 1\" at $FILE:13" "$FAILED"
}

function test_no_command_is_named_when_the_test_returned_the_status() {
  _read_failed '1 return 3' '3 bashunit::runner::execute_test_body src/exec.sh' '5 main bashunit'
  assert_same " at " "$FAILED"

  _read_failed
  assert_same " at " "$FAILED"
}

function test_a_failure_in_a_subshell_is_not_noted() {
  local _BASHUNIT_STATE_FAILURE_MARKER=$FILE _BASHUNIT_STATE_TEST_DEPTH=$BASH_SUBSHELL
  local _BASHUNIT_FAILED="1 sleep 1"

  set -e
  (bashunit::runner::note_failure)
  assert_file_not_exists "$FILE.command"

  bashunit::runner::note_failure
  assert_file_contains "$FILE.command" "sleep 1"
}

function test_a_failure_without_errexit_is_not_noted() {
  local _BASHUNIT_STATE_FAILURE_MARKER=$FILE _BASHUNIT_STATE_TEST_DEPTH=$BASH_SUBSHELL

  set +e
  bashunit::runner::note_failure

  assert_file_not_exists "$FILE.command"
}

function test_a_pipeline_is_named_with_its_line() {
  _write_code

  _read_failed '2 cat' "9 stopped_indented $FILE" '3 test_failed a_test.sh'
  if [ "${BASH_VERSINFO[0]}" -ge 5 ]; then
    assert_same "sleep 3 # { at $FILE:9" "$FAILED"
  else
    assert_same " at " "$FAILED"
  fi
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
