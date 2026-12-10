#!/usr/bin/env bash

# run_bashunit lives in tests/bootstrap.sh and starts every nested acceptance run.

function set_up() {
  WORK_DIR="$(bashunit::temp_dir)"
}

function test_run_bashunit_returns_the_exit_code_of_the_run() {
  local exit_code=0
  run_bashunit --no-parallel --simple \
    tests/acceptance/fixtures/test_bashunit_when_a_test_fail.sh >/dev/null 2>&1 || exit_code=$?

  assert_same 1 "$exit_code"
}

function test_run_bashunit_passes_a_path_with_spaces_through() {
  local dir="$WORK_DIR/with space"
  mkdir -p "$dir"
  printf '%s\n' '#!/usr/bin/env bash' 'function test_ok() { assert_same 1 1; }' >"$dir/spaced_test.sh"

  local output
  output="$(run_bashunit --no-parallel --simple "$dir/spaced_test.sh" 2>&1)"

  assert_contains "1 passed" "$output"
}

function test_run_bashunit_reads_the_env_file_named_by_test_env_file() {
  local marker="$WORK_DIR/env-file-was-read"
  local TEST_ENV_FILE="$WORK_DIR/marker.env"
  printf ': >"%s"\n' "$marker" >"$TEST_ENV_FILE"

  run_bashunit --no-parallel --simple tests/acceptance/fixtures/test_bashunit_when_a_test_passes.sh >/dev/null 2>&1

  assert_file_exists "$marker"
}

function test_run_bashunit_keeps_a_flag_that_overrides_the_env_file() {
  local TEST_ENV_FILE="$WORK_DIR/simple.env"
  printf 'BASHUNIT_SIMPLE_OUTPUT=true\n' >"$TEST_ENV_FILE"

  local output
  output="$(run_bashunit --no-parallel --detailed \
    tests/acceptance/fixtures/test_bashunit_when_a_test_passes.sh 2>&1)"

  assert_contains "Passed" "$output"
}
