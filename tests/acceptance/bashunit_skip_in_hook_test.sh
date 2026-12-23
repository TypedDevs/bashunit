#!/usr/bin/env bash

function set_up_before_script() {
  FIXTURES="tests/acceptance/fixtures"
  TEST_HOOK="$FIXTURES/test_bashunit_skip_in_set_up.sh"
  FILE_HOOK="$FIXTURES/test_bashunit_skip_in_set_up_before_script.sh"
}

function set_up() {
  LOG="$(bashunit::temp_file)"
  STATUS=0
}

# Arguments: $1 - the helper that the hook calls, $2... - arguments for bashunit
function run_fixture() {
  OUTPUT=$(LOG="$LOG" SKIP_WITH="$1" NO_COLOR=1 run_bashunit "${@:2}" 2>&1) || STATUS=$?
}

function provide_skip_helpers() {
  echo "skip"
  echo "skip_if"
  echo "errexit"
}

# @data_provider provide_skip_helpers
function test_a_skip_in_set_up_skips_the_test() {
  run_fixture "$1" --no-parallel --detailed "$TEST_HOOK"

  assert_same 0 "$STATUS"
  assert_contains "↷ Skipped: That needs docker" "$OUTPUT"
  assert_contains "no docker" "$OUTPUT"
  assert_contains "1 skipped, 1 total" "$OUTPUT"
  assert_not_contains "Error" "$OUTPUT"
  assert_same "tear_down" "$(cat "$LOG")"
}

function provide_skips_of_a_file() {
  echo "skip --no-parallel"
  echo "skip --parallel"
  echo "skip_if --no-parallel"
  echo "skip_if --parallel"
  echo "helper --no-parallel"
  echo "helper --parallel"
  echo "errexit --no-parallel"
  echo "errexit --parallel"
  echo "subshell --no-parallel"
  echo "subshell --parallel"
}

# @data_provider provide_skips_of_a_file
function test_a_skip_in_set_up_before_script_skips_the_tests_of_the_file() {
  run_fixture "$1" "$2" --detailed "$FILE_HOOK" "$FIXTURES/test_bashunit_when_a_test_passes.sh"

  assert_same 0 "$STATUS"
  assert_contains "↷ Skipped: First that needs docker" "$OUTPUT"
  assert_contains "↷ Skipped: Second that needs docker" "$OUTPUT"
  assert_contains "2 skipped" "$OUTPUT"
  assert_not_contains "stopped" "$OUTPUT"
  assert_not_contains "failed" "$OUTPUT"
  assert_contains "✓ Passed" "$OUTPUT"
  assert_same "tear_down_after_script" "$(cat "$LOG")"
}

function test_a_failing_command_after_a_skip_fails_the_hook() {
  local fixture
  for fixture in "$TEST_HOOK" "$FILE_HOOK"; do
    STATUS=0
    run_fixture failure --no-parallel --detailed "$fixture"

    assert_same 1 "$STATUS"
    assert_contains "✗ Error: Set up" "$OUTPUT"
  done
}

function test_a_condition_that_is_not_met_leaves_the_hook_running() {
  run_fixture not_met --no-parallel --detailed "$TEST_HOOK"

  assert_contains "1 failed, 1 total" "$OUTPUT"
  assert_same $'set_up went on\ntest\ntear_down' "$(cat "$LOG")"
}

function test_a_condition_that_is_not_met_leaves_the_hook_of_the_file_running() {
  run_fixture not_met --no-parallel --detailed --filter test_second "$FILE_HOOK"

  assert_contains "1 failed, 1 total" "$OUTPUT"
  assert_same $'set_up_before_script went on\nset_up\ntest\ntear_down\ntear_down_after_script' "$(cat "$LOG")"
}

function test_a_failed_assertion_before_the_skip_still_fails_the_hook() {
  run_fixture assertion --no-parallel --detailed "$FILE_HOOK"

  assert_same 1 "$STATUS"
  assert_contains "✗ Error: Set up before script" "$OUTPUT"
  assert_contains "Expected 'a failure'" "$OUTPUT"
}

function test_reports_name_the_reason_of_the_file() {
  local report
  report="$(bashunit::temp_file)"
  run_fixture skip_if --no-parallel --report-junit "$report" "$FILE_HOOK"

  assert_contains 'skipped="2"' "$(cat "$report")"
  assert_contains "no docker" "$(cat "$report")"
}

function test_a_skipped_file_does_not_skip_the_next_one() {
  local next
  next="$(bashunit::temp_dir)/next_test.sh"
  printf 'function test_of_the_next_file() { assert_same 1 1; }\n' >"$next"

  run_fixture skip_if --no-parallel --detailed "$FILE_HOOK" "$next"

  assert_contains "✓ Passed: Of the next file" "$OUTPUT"
}
