#!/usr/bin/env bash

# What a worker writes to stderr outside of a test must be in the output. The main shell runs
# the provider too, to count the tests, so the message alone proves nothing: the two modes have
# to print the same.

FIXTURE="tests/acceptance/fixtures/test_worker_stderr.sh"

function _count_diagnostic_in() {
  local parallel_flag="$1"

  ./bashunit "$parallel_flag" "$FIXTURE" 2>&1 |
    grep -c "WORKER-SCOPE-DIAGNOSTIC"
}

function test_parallel_reports_worker_stderr_as_often_as_sequential() {
  local sequential parallel
  sequential="$(_count_diagnostic_in --no-parallel)"
  parallel="$(_count_diagnostic_in --parallel)"

  assert_not_equals "0" "$sequential"
  assert_equals "$sequential" "$parallel"
}

function test_parallel_run_attributes_worker_stderr_to_its_file() {
  local output
  output=$(./bashunit --parallel "$FIXTURE" 2>&1)

  # On a system without parallel runs, such as FreeBSD, there is no worker. Then stderr
  # reaches the terminal directly and there is no block to attribute.
  case "$output" in
  *"Fallback using --no-parallel"*)
    bashunit::skip "--parallel is not supported on this platform"
    return 0
    ;;
  esac

  assert_contains "Stderr from $FIXTURE" "$output"
}

function test_parallel_run_stays_quiet_when_no_worker_writes_stderr() {
  local output
  output=$(./bashunit --parallel tests/acceptance/fixtures/test_coverage_engine.sh 2>&1)

  assert_not_contains "Stderr from" "$output"
}
