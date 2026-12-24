#!/usr/bin/env bash

function test_bootstrap_receives_arguments_via_env_flag() {
  local output
  output=$(./bashunit --no-parallel --simple \
    --env "tests/acceptance/fixtures/bootstrap_with_args.sh hello world" \
    tests/acceptance/fixtures/test_bootstrap_args.sh 2>&1) || true

  assert_contains "All tests passed" "$output"
}

function test_bootstrap_without_arguments_still_works() {
  local output
  output=$(run_bashunit --no-parallel --simple \
    tests/acceptance/fixtures/test_bashunit_when_a_test_passes.sh 2>&1) || true

  assert_contains "All tests passed" "$output"
}

function test_bootstrap_args_via_env_variable() {
  local output
  # Use --env flag to set the bootstrap file (avoiding .env override),
  # but use BASHUNIT_BOOTSTRAP_ARGS from environment
  output=$(BASHUNIT_BOOTSTRAP_ARGS="hello world" \
    ./bashunit --no-parallel --simple --skip-env-file \
    --env "tests/acceptance/fixtures/bootstrap_with_args.sh" \
    tests/acceptance/fixtures/test_bootstrap_args.sh 2>&1) || true

  assert_contains "All tests passed" "$output"
}

# Without arguments, `source` hands a file those of the function that calls it.
# @data_provider provide_commands
function test_a_bootstrap_without_arguments_gets_none_of_bashunit() {
  local dir output
  dir="$(bashunit::temp_dir)"
  # shellcheck disable=SC2016
  printf '%s\n' 'echo "$# arguments, first ${1:-none}"' >"$dir/boot.sh"
  printf '%s\n' 'function test_a() { assert_same 1 1; }' 'function bench_a() { :; }' >"$dir/a_test.sh"

  output=$(./bashunit "$1" --skip-env-file --boot "$dir/boot.sh" --filter a "$dir/a_test.sh" 2>&1)

  assert_contains "0 arguments, first none" "$output"
}

function provide_commands() {
  bashunit::data_set test
  bashunit::data_set bench
}
