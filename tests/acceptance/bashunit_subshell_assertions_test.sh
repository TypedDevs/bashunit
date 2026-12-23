#!/usr/bin/env bash
set -euo pipefail

# A pipe runs its loop in a subshell, so the counters that an assertion changes there are
# lost. A failure in it left the test green.

function set_up_before_script() {
  BASHUNIT_BIN="$PWD/bashunit"
}

function set_up() {
  DIR="$(bashunit::temp_dir)"
}

# Arguments: $1 - the body of the test, $@ - options
function _run_body() {
  printf 'function test_%s() {\n%s\n}\n' body "$1" >"$DIR/a_test.sh"
  shift
  STATUS=0
  OUTPUT="$(cd "$DIR" && "$BASHUNIT_BIN" --skip-env-file --no-color "$@" a_test.sh 2>&1)" || STATUS=$?
}

# @data_provider provide_failures_in_a_subshell
function test_a_failure_in_a_subshell_fails_the_test() {
  local option
  for option in --no-parallel --parallel --strict; do
    _run_body "  assert_same 1 1
  $1" "$option"

    assert_same 1 "$STATUS"
    assert_contains "✗ Failed: Body" "$OUTPUT"
    assert_contains "    but got  'actual'
    at a_test.sh:3" "$OUTPUT"
    assert_contains "Tests:      0 passed, 1 failed, 1 total
Assertions: 1 passed, 1 failed, 2 total" "$OUTPUT"
  done
}

function provide_failures_in_a_subshell() {
  bashunit::data_set 'echo actual | while read -r text; do assert_same expected "$text"; done'
  bashunit::data_set '( cd / && assert_same expected actual )'
  bashunit::data_set 'assert_same expected actual & wait'
  bashunit::data_set '( ( assert_same expected actual ) )'
  bashunit::data_set 'x=$(assert_same expected actual >&5)'
}

function test_a_passed_assertion_in_a_subshell_counts() {
  _run_body '  printf "%s\n" a a a | while read -r text; do assert_same a "$text"; done'

  assert_same 0 "$STATUS"
  assert_contains "✓ Passed: Body" "$OUTPUT"
  assert_contains "Assertions: 3 passed, 3 total" "$OUTPUT"
}

# How to test an own assertion: its failure is in the text, not in the test.
function test_an_assertion_whose_output_is_captured_does_not_count() {
  _run_body '  assert_contains "✗ Failed" "$(assert_same 1 2)"
  (assert_same 1 2) >text
  assert_contains "✗ Failed" "$(cat text)"
  assert_assertion_fails assert_same 1 2'

  assert_same 0 "$STATUS"
  assert_contains "Assertions: 3 passed, 3 total" "$OUTPUT"
}

# All of them write at the same time, and a long text takes several steps.
function test_every_failure_of_several_jobs_counts() {
  _run_body '  local i text="$(printf "%05000d" 0)"
  for i in 1 2 3 4 5 6 7 8; do assert_same "expected $i" "$i $text" & done
  wait'

  assert_contains "Assertions: 8 failed, 8 total" "$OUTPUT"
  local i list=${OUTPUT#*"There was 1 failure:"}
  for i in 1 2 3 4 5 6 7 8; do
    assert_contains "'expected $i'" "$list"
  done
}

# @data_provider provide_umasks
function test_the_results_are_kept_with_every_umask() {
  _run_body "  umask $1
  "'echo a | while read -r text; do assert_same a "$text"; done
  echo b | while read -r text; do assert_same expected "$text"; done
  assert_own c
}
function assert_own() {
  bashunit::assert_once "own text" "$1"
  echo "$1" | while read -r text; do assert_same expected "$text"; done'

  assert_contains "but got  'b'" "$OUTPUT"
  assert_contains "Expected 'own text'
    but got  'c'" "$OUTPUT"
  assert_contains "Assertions: 1 passed, 2 failed, 3 total" "$OUTPUT"
}

function provide_umasks() {
  bashunit::data_set 777
  bashunit::data_set 222
  bashunit::data_set 0400
}

# On macOS, the system does not always find a descriptor while another process asks for its own.
function test_no_result_is_lost_while_other_tests_ask_for_their_output() {
  local name output
  for name in one two three four; do
    printf 'function test_%s() { (for ((i = 0; i < 1000; i++)); do assert_same 1 1; done); }\n' "$name"
  done >"$DIR/a_test.sh"

  output="$(cd "$DIR" && "$BASHUNIT_BIN" --skip-env-file --no-color --parallel --jobs 4 a_test.sh 2>&1)"

  assert_contains "Assertions: 4000 passed, 4000 total" "$output"
}

function test_a_failure_is_kept_when_the_test_deletes_the_folder_of_the_run() {
  _run_body '  rm -rf "$_BASHUNIT_RUN_OUTPUT_DIR"
  echo b | while read -r text; do assert_same expected "$text"; done'

  assert_same 1 "$STATUS"
  assert_contains "but got  'b'" "$OUTPUT"
  assert_contains "Assertions: 1 failed, 1 total" "$OUTPUT"
}

# For example, the disk can be full.
function test_a_failure_whose_text_is_lost_still_fails_the_test() {
  local lost="The text of an assertion in a subshell could not be saved."
  _run_body '  MKTEMP=false
  echo c | while read -r text; do assert_same expected "$text"; done'
  assert_contains "$lost" "$OUTPUT"
  assert_contains "1 failed, 1 total" "$OUTPUT"

  _run_body '  MKTEMP=false
  assert_own c
}
function assert_own() {
  bashunit::assert_once
  echo "$1" | while read -r text; do assert_same expected "$text"; done'

  assert_same 1 "$STATUS"
  assert_contains "✗ Failed: Body" "$OUTPUT"
  assert_contains "Message: '$lost'" "$OUTPUT"
  assert_contains "1 failed, 1 total" "$OUTPUT"
  assert_file_not_exists "$DIR/lost"
  assert_file_not_exists "$DIR/.lost"
}

function test_failures_in_and_behind_a_subshell_keep_their_order() {
  _run_body '  echo first | while read -r text; do assert_same expected "$text"; done
  assert_same expected second
  echo third | while read -r text; do bashunit::fail "$text"; done' --run-all

  assert_contains "Assertions: 3 failed, 3 total" "$OUTPUT"
  local list=${OUTPUT#*"There was 1 failure:"}
  assert_matches "first.*second.*third" "$(printf '%s' "$list" | tr '\n' ' ')"
}

# @data_provider provide_hooks
function test_a_failure_in_a_subshell_of_a_hook_fails_the_test() {
  _run_body "  assert_same 1 1
}
function $1() {
  echo actual | while read -r text; do assert_same expected \"\$text\"; done"

  assert_same 1 "$STATUS"
  assert_contains "but got  'actual'" "$OUTPUT"
  assert_contains "1 failed, 1 total" "$OUTPUT"
}

function provide_hooks() {
  bashunit::data_set set_up
  bashunit::data_set tear_down
}

function test_an_own_assertion_in_a_subshell_reports_every_call_once() {
  _run_body '  printf "%s\n" 200 500 404 | while read -r text; do assert_http_success "$text"; done
}
function assert_http_success() {
  bashunit::assert_once "a 2xx status" "$1"
  assert_greater_than 199 "$1"
  assert_less_than 300 "$1"
  assert_same 3 "${#1}"' --run-all

  assert_same 1 "$STATUS"
  assert_contains "Assertions: 1 passed, 2 failed, 3 total" "$OUTPUT"
  assert_contains "Expected 'a 2xx status'
    but got  '500'" "$OUTPUT"
  assert_contains "Expected 'a 2xx status'
    but got  '404'" "$OUTPUT"
}

# The marker belongs to the shell of the test, the failures to two subshells.
function test_an_own_assertion_with_pipes_reports_one_failure() {
  _run_body '  assert_files_are_there "$PWD" /nope /nope2
  assert_files_are_there "$PWD"
}
function assert_files_are_there() {
  bashunit::assert_once "files that exist" "$*"
  printf "%s\n" "$@" | while read -r text; do assert_directory_exists "$text"; done
  printf "%s\n" "$@" | while read -r text; do assert_directory_exists "$text"; done' --run-all

  assert_same 1 "$STATUS"
  assert_contains "Assertions: 1 passed, 1 failed, 2 total" "$OUTPUT"
  assert_contains "Expected 'files that exist'" "$OUTPUT"
  assert_contains "at a_test.sh:2" "$OUTPUT"
}

function test_a_test_of_an_own_assertion_sees_what_fails_behind_its_pipe() {
  _run_body '  assert_assertion_fails_with "to exist" assert_folders "$PWD" /nope
  assert_assertion_passes assert_folders "$PWD" /
}
function assert_folders() {
  printf "%s\n" "$@" | while read -r text; do assert_directory_exists "$text"; done'

  assert_contains "Assertions: 2 passed, 2 total" "$OUTPUT"
  assert_same 0 "$STATUS"
}

# @data_provider provide_file_hooks
function test_a_failure_in_a_subshell_of_a_file_hook_fails_the_run() {
  _run_body "  assert_same 1 1
}
function $1() {
  echo actual | while read -r text; do assert_same expected \"\$text\"; done"

  assert_same 1 "$STATUS"
  assert_contains "but got  'actual'" "$OUTPUT"
}

function provide_file_hooks() {
  bashunit::data_set set_up_before_script
  bashunit::data_set tear_down_after_script
}

function test_a_skip_in_a_subshell_skips_the_test() {
  _run_body '  echo linux | while read -r text; do bashunit::skip "not on $text"; done'

  assert_contains "↷ Skipped: Body" "$OUTPUT"
  assert_contains "not on linux" "$OUTPUT"
  assert_contains "Tests:      1 skipped, 1 total" "$OUTPUT"
}

function test_the_reports_have_a_failure_in_a_subshell() {
  _run_body '  assert_same 1 1
  echo actual | while read -r text; do assert_same expected "$text"; done' --log-junit r.xml --report-json r.json

  assert_contains "<failure message=\"Expected &apos;expected&apos; but got &apos;actual&apos;\"" "$(cat "$DIR/r.xml")"
  assert_contains '"line": 3' "$(cat "$DIR/r.json")"

  _run_body '  assert_own a
}
function assert_own() {
  bashunit::assert_once "a text"
  echo "$1" | while read -r text; do assert_same expected "$text"; done' --report-json r.json
  assert_contains '"line": 2' "$(cat "$DIR/r.json")"
}

# While the file loads, bashunit must not open anything that outlives it.
function test_a_test_file_can_use_descriptors_and_start_processes() {
  local start=$SECONDS
  printf '%s\n' 'exec 5>log' 'sleep 200 >/dev/null 2>&1 </dev/null &' 'echo $! >pid' \
    'function set_up_before_script() { echo before >&5; }' 'function tear_down_after_script() { echo after >&5; }' \
    "function test_with_a_process() { assert_same 1 1; }" >"$DIR/a_test.sh"

  OUTPUT="$(cd "$DIR" && "$BASHUNIT_BIN" --skip-env-file --no-color --no-parallel a_test.sh 2>&1 | cat)"
  kill "$(cat "$DIR/pid")"

  assert_contains "Tests:      1 passed, 1 total" "$OUTPUT"
  assert_same $'before\nafter' "$(cat "$DIR/log")"
  # Many seconds, because other tests can keep the machine busy.
  assert_less_than 190 "$((SECONDS - start))"
}
