#!/usr/bin/env bash
set -euo pipefail

# Replacing `read` is the usual way to fake user input. bashunit reads with it too, and its
# loops would never end with an answer of the double.

RUN_LIMIT=300

function set_up() {
  DIR="$(bashunit::temp_dir)"
  FIXTURE="$DIR/mocked_test.sh"
  cat >"$FIXTURE" <<'SH'
function ask() {
  local answer=""
  read -r answer
  echo "you said $answer"
}
function answer_yes() { eval "$2=yes"; }
SH
}

# Stops the run after 30 seconds, so a loop without end fails instead of hanging.
function _run() {
  local ticks=0
  STATUS=0
  NESTED_BASHUNIT="$PWD/bashunit" ./bashunit --skip-env-file --no-color "$@" "$FIXTURE" >"$DIR/output" 2>&1 &
  local pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    if [ "$ticks" -eq "$RUN_LIMIT" ]; then
      # bashunit stops its workers, which have process groups of their own.
      kill -TERM "$pid" 2>/dev/null || true
    elif [ "$ticks" -eq "$((RUN_LIMIT + 100))" ]; then
      kill -KILL "$pid" 2>/dev/null || true
    fi
    sleep 0.1
    ticks=$((ticks + 1))
  done
  wait "$pid" 2>/dev/null || STATUS=$?
  OUTPUT=$(cat "$DIR/output")
}

function provide_modes() {
  bashunit::data_set --no-parallel
  bashunit::data_set --parallel
}

# @data_provider provide_modes
function test_a_mocked_read_answers_the_code_under_test_only() {
  cat >>"$FIXTURE" <<'SH'
function tear_down() { echo "from tear_down"; }
function test_mock() {
  bashunit::mock read answer_yes
  assert_same "you said yes" "$(ask)"
}
function test_spy() {
  bashunit::spy read
  bashunit::spy ls
  ask >/dev/null
  ls -la
  assert_have_been_called_times 1 read
  assert_have_been_called_with_any ls "-la"
}
function test_read_as_the_command_of_an_assertion() {
  bashunit::spy read 1
  assert_false read -r x
  assert_false "eval read -r x"
  assert_duration_less_than "read -r x" 5000
  assert_have_been_called_times 3 read
}
function test_assertion_that_reads_lines() {
  bashunit::mock read answer_yes
  assert_line_count 3 $'a\nb\nc'
}
function test_run_started_by_a_test() {
  bashunit::mock read 1
  assert_same 0 "$("$NESTED_BASHUNIT" --version >/dev/null 2>&1; echo $?)"
}
function answer_no() { eval "$2=no"; }
function test_sequence() {
  bashunit::mock_sequence read answer_yes answer_no
  ask >"$BASHUNIT_TEMP_DIR/answers.$$"
  ask >>"$BASHUNIT_TEMP_DIR/answers.$$"
  assert_same $'you said yes\nyou said no' "$(cat "$BASHUNIT_TEMP_DIR/answers.$$")"
  rm "$BASHUNIT_TEMP_DIR/answers.$$"
}
function test_failing() {
  bashunit::mock read true
  assert_same $'one\ntwo' $'one\nthree'
}
SH

  _run "$1"

  assert_same 1 "$STATUS"
  assert_contains "6 passed, 1 failed, 7 total" "$(printf '%s' "$OUTPUT" | tr -s ' ')"
}

# @data_provider provide_modes
function test_a_read_that_is_mocked_for_the_whole_file_does_not_hang_the_run() {
  cat >>"$FIXTURE" <<'SH'
function set_up_before_script() { bashunit::mock read answer_yes; echo "from the hook"; }
function provide() { bashunit::data_set 1; bashunit::data_set 2; }
# @data_provider provide
function test_with_rows() { assert_same "you said yes" "$(ask)"; }
function test_failing_with_a_file_mock() { assert_same 1 2; }
SH

  _run "$1"

  assert_same 1 "$STATUS"
  assert_contains "2 passed, 1 failed, 3 total" "$(printf '%s' "$OUTPUT" | tr -s ' ')"
}
