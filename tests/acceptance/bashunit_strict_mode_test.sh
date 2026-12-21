#!/usr/bin/env bash

function test_permissive_mode_allows_unset_variables() {
  local output
  output=$(BASHUNIT_STRICT_MODE=false ./bashunit --no-parallel --simple --skip-env-file --env "$TEST_ENV_FILE" \
    tests/acceptance/fixtures/strict_mode_unset_variable.sh 2>&1) || true

  assert_contains "All tests passed" "$output"
}

function test_strict_mode_fails_on_unset_variables() {
  local output
  output=$(BASHUNIT_STRICT_MODE=true ./bashunit --no-parallel --simple --skip-env-file --env "$TEST_ENV_FILE" \
    tests/acceptance/fixtures/strict_mode_unset_variable.sh 2>&1) || true

  assert_contains "failed" "$output"
}

function test_permissive_mode_allows_nonzero_returns() {
  local output
  output=$(BASHUNIT_STRICT_MODE=false ./bashunit --no-parallel --simple --skip-env-file --env "$TEST_ENV_FILE" \
    tests/acceptance/fixtures/strict_mode_nonzero_return.sh 2>&1) || true

  assert_contains "All tests passed" "$output"
}

function test_strict_mode_fails_on_nonzero_returns() {
  local output
  output=$(BASHUNIT_STRICT_MODE=true ./bashunit --no-parallel --simple --skip-env-file --env "$TEST_ENV_FILE" \
    tests/acceptance/fixtures/strict_mode_nonzero_return.sh 2>&1) || true

  assert_contains "failed" "$output"
}

function test_strict_mode_fails_on_unset_variable_in_set_up() {
  local output
  output=$(BASHUNIT_STRICT_MODE=true ./bashunit --no-parallel --simple --skip-env-file --env "$TEST_ENV_FILE" \
    tests/acceptance/fixtures/strict_mode_setup_unset_variable.sh 2>&1) || true

  assert_contains "failed" "$output"
}

function test_strict_mode_reports_an_omitted_variadic_actual_as_a_usage_error() {
  local output
  output=$(BASHUNIT_STRICT_MODE=true ./bashunit --no-parallel --simple --skip-env-file --env "$TEST_ENV_FILE" \
    tests/acceptance/fixtures/strict_mode_variadic_actual_omitted.sh 2>&1) || true

  assert_not_contains "unbound variable" "$output"
  assert_contains "✗ Error" "$output"
  assert_contains "assert_contains expects 2 arguments (expected, actual), got 1" "$output"
  assert_contains "assert_string_starts_with expects 2 arguments (expected, actual), got 1" "$output"
}

function test_cli_flag_overrides_env_var() {
  local output
  output=$(BASHUNIT_STRICT_MODE=false ./bashunit \
    --no-parallel --simple --skip-env-file --strict --env "$TEST_ENV_FILE" \
    tests/acceptance/fixtures/strict_mode_unset_variable.sh 2>&1) || true

  assert_contains "failed" "$output"
}

# On Bash 3.0, --strict turned on a pipefail that hid the failing command, so
# strict mode passed a hook that the default mode fails.
function test_strict_mode_fails_on_a_failing_command_in_a_hook() {
  local dir hook output status
  dir="$(bashunit::temp_dir)"

  for hook in set_up set_up_before_script; do
    printf 'function %s() { ls "%s/missing"; }\nfunction test_after_the_hook() { assert_same 1 1; }\n' \
      "$hook" "$dir" >"$dir/${hook}_test.sh"
    status=0
    output=$(./bashunit --no-parallel --simple --skip-env-file --strict "$dir/${hook}_test.sh" 2>&1) || status=$?
    assert_same "$hook exits 1" "$hook exits $status"
    assert_contains "1 failed" "$output"
  done
}
