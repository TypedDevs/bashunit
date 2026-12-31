#!/usr/bin/env bash
set -euo pipefail

function set_up_before_script() {
  TEST_ENV_FILE_SIMPLE="tests/acceptance/fixtures/.env.simple"
}

function test_bashunit_when_a_test_passes_verbose_output_env() {
  local test_file=./tests/acceptance/fixtures/test_bashunit_when_a_test_passes.sh

  local output exit_code=0
  output="$(run_bashunit --no-parallel "$test_file")" || exit_code=$?
  assert_match_snapshot "$output"
  assert_successful_code "" "" "$exit_code"
}

function test_bashunit_when_a_test_passes_verbose_output_option() {
  local test_file=./tests/acceptance/fixtures/test_bashunit_when_a_test_passes.sh

  local output exit_code=0
  output="$(./bashunit --no-parallel --env "$TEST_ENV_FILE_SIMPLE" "$test_file" --detailed)" || exit_code=$?
  assert_match_snapshot "$output"
  assert_successful_code "" "" "$exit_code"
}

function test_different_verbose_snapshots_matches() {
  local prefix=tests/acceptance/snapshots/bashunit_pass_test_sh.test_bashunit_when_a_test_passes_verbose_output
  assert_files_equals "${prefix}_env.snapshot" "${prefix}_option.snapshot"
}

function test_bashunit_when_a_test_passes_simple_output_env() {
  local test_file=./tests/acceptance/fixtures/test_bashunit_when_a_test_passes.sh

  local output exit_code=0
  output="$(./bashunit --no-parallel --env "$TEST_ENV_FILE_SIMPLE" "$test_file")" || exit_code=$?
  assert_match_snapshot "$output"
  assert_successful_code "" "" "$exit_code"
}

function test_bashunit_when_a_test_passes_simple_output_option() {
  local test_file=./tests/acceptance/fixtures/test_bashunit_when_a_test_passes.sh

  local output exit_code=0
  output="$(run_bashunit --no-parallel "$test_file" --simple)" || exit_code=$?
  assert_match_snapshot "$output"
  assert_successful_code "" "" "$exit_code"
}

function test_different_simple_snapshots_matches() {
  local prefix=tests/acceptance/snapshots/bashunit_pass_test_sh.test_bashunit_when_a_test_passes_simple_output
  assert_files_equals "${prefix}_env.snapshot" "${prefix}_option.snapshot"
}
