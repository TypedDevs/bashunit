#!/usr/bin/env bash
# shellcheck disable=SC2016 # fixture lines are written literally, not expanded
set -euo pipefail

# On Bash 3 the time to read the result of a test grew with the square of what the
# test printed: these runs took minutes.

function _run_long_output() {
  local dir
  dir="$(bashunit::temp_dir long_output)"
  printf '%s\n' 'function test_long_output() {' '  local i' \
    '  for ((i = 1; i <= 4000; i++)); do echo "line $i that a test prints"; done' \
    "  $1" '}' >"$dir/a_test.sh"

  STATUS=0
  SECONDS=0
  OUTPUT="$(LC_ALL=C ./bashunit --skip-env-file --no-color "$2" "$dir/a_test.sh" 2>&1)" || STATUS=$?
}

function provide_modes() {
  bashunit::data_set --no-parallel
  bashunit::data_set --parallel
}

# @data_provider provide_modes
function test_a_passing_test_with_a_long_output_is_fast() {
  _run_long_output "assert_same 1 1" "$1"

  assert_same 0 "$STATUS"
  assert_less_than 10 "$SECONDS"
}

# @data_provider provide_endings
function test_a_failing_test_keeps_its_long_output_and_is_fast() {
  _run_long_output "$1" --no-parallel

  assert_same 1 "$STATUS"
  assert_contains "$2" "$OUTPUT"
  assert_contains "|      line 1 that a test prints"$'\n' "$OUTPUT"
  assert_contains "|      line 4000 that a test prints"$'\n' "$OUTPUT"
  assert_less_than 10 "$SECONDS"
}

function provide_endings() {
  bashunit::data_set "assert_same 1 2" "✗ Failed: Long output"
  bashunit::data_set "no_such_command" "no_such_command: command not found"
  bashunit::data_set "assert_same 1" "assert_same expects 2 arguments"
}

# A long line, as in the answer of a server, with the error right behind it.
function test_an_error_after_a_long_line_is_found_and_fast() {
  _run_long_output 'printf "%080000d" 7; no_such_command' --no-parallel

  assert_same 1 "$STATUS"
  assert_contains $'✗ Error: Long output\n    no_such_command: command not found\n    at ' "$OUTPUT"
  assert_contains "a_test.sh:4"$'\n' "$OUTPUT"
  assert_contains $'0007\n' "$OUTPUT"
  assert_less_than 10 "$SECONDS"
}

# The text goes through a file, which the umask makes unreadable.
function test_a_long_failure_keeps_its_text_after_a_umask() {
  _run_long_output 'umask 777; assert_empty "$(printf "%5000s" end)"' --no-parallel

  assert_same 1 "$STATUS"
  assert_contains "✗ Failed: Long output"$'\n'"    Expected 'to be empty'"$'\n'"    but got  ' " "$OUTPUT"
}

function test_verbose_shows_the_wrong_use_of_an_assertion() {
  _run_long_output 'assert_same 1' --verbose

  assert_contains "bashunit: assertion usage error: assert_same expects 2 arguments" "$OUTPUT"
}

function test_several_long_failures_of_a_test_are_fast() {
  BASHUNIT_STOP_ON_ASSERTION_FAILURE=false _run_long_output \
    'local text; text="$(for ((i = 1; i <= 2000; i++)); do echo "text $i"; done)"
  assert_same "$text" a; assert_same b "$text"' --no-parallel

  assert_same 1 "$STATUS"
  assert_contains "Assertions: 2 failed, 2 total" "$OUTPUT"
  assert_less_than 15 "$SECONDS"
}

# The failure shows the text, so it is as long as the output above.
# @data_provider provide_modes
function test_a_failed_assertion_on_a_long_text_is_fast() {
  _run_long_output 'assert_contains "missing" "$(for ((i = 1; i <= 4000; i++)); do echo "text $i"; done)"' "$1"

  assert_same 1 "$STATUS"
  assert_contains "✗ Failed: Long output" "$OUTPUT"
  assert_contains "text 4000" "$OUTPUT"
  assert_contains "Tests:      1 failed, 1 total" "$OUTPUT"
  assert_less_than 15 "$SECONDS"
}

# @data_provider provide_hooks
function test_a_failed_hook_with_a_long_output_is_fast() {
  local dir output status=0
  dir="$(bashunit::temp_dir long_hook)"
  printf '%s\n' "function $1() {" '  local i' \
    '  for ((i = 1; i <= 2000; i++)); do echo "line $i of the hook"; done' '  return 1' '}' \
    'function test_after_long_hook() { assert_same 1 1; }' >"$dir/a_test.sh"
  SECONDS=0

  output="$(LC_ALL=C ./bashunit --skip-env-file --no-color "$dir/a_test.sh" 2>&1)" || status=$?

  assert_same 1 "$status"
  assert_contains $'\n    line 1 of the hook\n    line 2 of the hook\n' "$output"
  assert_contains $'\n    line 2000 of the hook\n    at '"$dir/a_test.sh:1"$'\n' "$output"
  assert_less_than 15 "$SECONDS"
}

function provide_hooks() {
  bashunit::data_set set_up_before_script
  bashunit::data_set set_up
}

# @data_provider provide_formats
function test_the_report_of_a_long_failure_is_fast() {
  local dir output status=0
  dir="$(bashunit::temp_dir long_report)"
  printf '%s\n' 'function test_long_report() {' \
    '  assert_same "short" "$(for ((i = 1; i <= 2000; i++)); do echo "say \"$i\""; done)"' '}' >"$dir/a_test.sh"
  SECONDS=0

  output="$(./bashunit --skip-env-file --output "$1" "$dir/a_test.sh" 2>&1)" || status=$?

  assert_same 1 "$status"
  assert_contains "$2" "$output"
  assert_less_than 15 "$SECONDS"
}

function provide_formats() {
  bashunit::data_set json 'say \"2000\"'
  bashunit::data_set junit 'say &quot;2000&quot;'
  bashunit::data_set tap 'say "2000"'
}

# Bash 3.0 counts such bytes differently, which lost the result of the test.
# @data_provider provide_modes
function test_bytes_that_are_not_utf_8_do_not_lose_the_result() {
  local dir output status=0
  dir="$(bashunit::temp_dir invalid_bytes)"
  printf '%s\n' 'function test_bytes_and_failure() {' \
    '  printf "Jos\351\n\360\237\230\200 \377\376 end"' '  assert_same 1 2' '}' \
    'function test_bytes_and_late_output() {' '  printf "Jos\351\n"' '  assert_same 1 2' \
    '  (sleep 0.1; printf "late\351\n") &' '  sleep 0.3' '}' >"$dir/a_test.sh"

  output="$(LC_ALL=C.UTF-8 ./bashunit --skip-env-file --no-color "$1" "$dir/a_test.sh" 2>&1)" || status=$?

  assert_same 1 "$status"
  assert_contains "Tests:      2 failed, 2 total" "$output"
}

# The result follows the output of the test, so the output can look like one.
function test_an_output_that_looks_like_a_result_is_only_output() {
  _run_long_output 'echo "##ASSERTIONS_FAILED=7##ASSERTIONS_PASSED=9##"; assert_same 1 2' --no-parallel

  assert_contains "      ##ASSERTIONS_FAILED=7##ASSERTIONS_PASSED=9##" "$OUTPUT"
  assert_contains "Tests:      1 failed, 1 total" "$OUTPUT"
  assert_contains "Assertions: 1 failed, 1 total" "$OUTPUT"
}
