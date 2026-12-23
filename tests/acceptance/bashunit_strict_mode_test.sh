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

function provide_modes() {
  echo "--no-parallel"
  echo "--parallel"
}

# @data_provider provide_modes
function test_a_file_can_ask_for_errexit() {
  local log output status=0
  log="$(bashunit::temp_file)"
  output=$(LOG="$log" NO_COLOR=1 run_bashunit "$1" --detailed \
    tests/acceptance/fixtures/test_bashunit_errexit.sh \
    tests/acceptance/fixtures/test_bashunit_no_errexit.sh 2>&1) || status=$?

  assert_same 1 "$status"
  assert_contains "✗ Error: Command that fails in the middle
    The command 'false' failed with exit code 1
    at tests/acceptance/fixtures/test_bashunit_errexit.sh:7" "$output"
  assert_contains "✗ Error: Condition that fails in the middle
    The command '[ \"\$LOG\" = \"\" ]' failed with exit code 1
    at tests/acceptance/fixtures/test_bashunit_errexit.sh:12" "$output"
  assert_contains "✗ Failed: Assertion that fails in the middle
    Expected 'expected'
    but got  'actual'
    at tests/acceptance/fixtures/test_bashunit_errexit.sh:17" "$output"
  assert_contains "✗ Failed: Message that fails in the middle" "$output"
  assert_not_contains "unreachable" "$output"
  assert_contains "✓ Passed: Failures that are handled" "$output"
  assert_contains "✓ Passed: Unset variables and pipes are no failures" "$output"
  assert_contains "✓ Passed: Command that fails without errexit" "$output"
  assert_contains "3 passed, 4 failed, 7 total" "$output"
  assert_same 6 "$(grep -c "^tear_down$" "$log")"
  assert_same 0 "$(grep -c "^after" "$log")"
}

function test_all_assertions_run_with_errexit_when_the_run_asks_for_it() {
  local log
  log="$(bashunit::temp_file)"

  LOG="$log" run_bashunit --no-parallel --run-all --filter test_assertion_that_fails \
    tests/acceptance/fixtures/test_bashunit_errexit.sh >/dev/null 2>&1 || true

  assert_same $'after the assertion\ntear_down' "$(cat "$log")"
}

function test_strict_mode_names_the_command_that_failed_and_its_line() {
  local dir output
  dir="$(bashunit::temp_dir)"
  cat >"$dir/named_test.sh" <<'EOF'
function find_nothing() {
  true
  grep -q "no such text" /dev/null
}

function test_command_in_a_helper() {
  find_nothing
  assert_same "unreachable" "reached"
}

function test_status_of_the_test() {
  return 1
}
EOF

  output=$(NO_COLOR=1 run_bashunit --no-parallel --detailed --strict "$dir/named_test.sh" 2>&1) || true

  assert_contains "    The command 'grep -q \"no such text\" /dev/null' failed with exit code 1
    at $dir/named_test.sh:3" "$output"
  assert_contains "    The last command of the test failed with exit code 1
    at $dir/named_test.sh:11" "$output"
}

function test_an_error_does_not_name_a_command_that_did_not_end_the_test() {
  local dir output
  dir="$(bashunit::temp_dir)"
  cat >"$dir/other_test.sh" <<'EOF'
function test_exit_after_an_allowed_failure() {
  set +e
  grep -q x /dev/null
  set -e
  exit 1
}

function test_pipeline() {
  set -o noclobber
  grep x /dev/null | cat
}
EOF

  output=$(NO_COLOR=1 run_bashunit --no-parallel --detailed --strict "$dir/other_test.sh" 2>&1) || true

  assert_contains "✗ Error: Exit after an allowed failure
    The last command of the test failed with exit code 1" "$output"
  assert_not_contains "The command 'cat'" "$output"
}

# Before Bash 4.2, they end the shell with the status of the command before them.
# @data_provider provide_modes
function test_a_silenced_error_of_source_or_eval_fails_the_test() {
  local output
  output=$(NO_COLOR=1 run_bashunit "$1" --detailed --strict \
    tests/acceptance/fixtures/test_bashunit_silenced_errors.sh 2>&1) || true

  assert_contains "2 passed, 3 failed, 5 total" "$output"
  assert_not_contains "unreachable" "$output"
}

function test_an_exit_with_zero_in_an_err_trap_passes_without_strict() {
  local dir output
  dir="$(bashunit::temp_dir)"
  cat >"$dir/trap_test.sh" <<'TEST'
function test_eval() { assert_same 1 1; trap 'exit 0' ERR; eval '( exit 3 )'; }
function test_source() { assert_same 1 1; trap 'exit 0' ERR; source ./no_such_file.sh 2>/dev/null; }
TEST

  output=$(NO_COLOR=1 run_bashunit --no-parallel "$dir/trap_test.sh" 2>&1) || true

  assert_contains "2 passed, 2 total" "$output"
}

# Before Bash 4.2, such an expansion ends the shell with the status of the command before it.
# @data_provider provide_modes
function test_a_missing_required_value_fails_the_test() {
  local dir fixture=tests/acceptance/fixtures/test_bashunit_required_variables.sh output option
  dir="$(bashunit::temp_dir)"
  { echo "# bashunit: errexit" && cat "$fixture"; } >"$dir/errexit_test.sh"

  for option in "--strict $fixture" "$fixture" "$dir/errexit_test.sh"; do
    # shellcheck disable=SC2086 # an option and a path
    output=$(NO_COLOR=1 run_bashunit "$1" --detailed $option 2>&1) || true

    assert_contains "2 passed, 3 failed, 5 total" "$output"
    assert_contains "✗ Error: Required value in a function" "$output"
    assert_contains "NEVER_SET: this folder is needed" "$output"
    assert_not_contains "unreachable" "$output"
  done
}
