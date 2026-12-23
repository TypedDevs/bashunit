#!/usr/bin/env bash
set -euo pipefail

# Regression guards for #836. A failing set_up_before_script used to produce
# three different outcomes depending on the shape of the hook's last statement
# and the bash version: visible failure (ERR-trap path), silently ignored
# (&&-guard on bash 3.2, real hook status was discarded), or silent failures
# with an off-by-one count (bash >= 4, where the ERR trap fired a second time
# in execute_file_hook's own scope and returned before the failure was
# recorded). One defined behavior now: every test in the file is marked failed
# with an attributed message, counts stay consistent, and the suite continues.

FIXTURES="tests/acceptance/fixtures/hook_failure"

function test_hook_failure_is_attributed_and_suite_continues() {
  local output
  local exit_code=0
  # --detailed: a parent running --simple still exports it (#837), and simple
  # mode would drop the attributed progress lines this test greps for.
  output=$(./bashunit --no-parallel --detailed --skip-env-file \
    "$FIXTURES/plain_hook.sh" "$FIXTURES/guard_hook.sh" "$FIXTURES/later.sh" 2>&1) || exit_code=$?

  assert_general_error "" "" "$exit_code"
  # One attributed error line per failing file. The summary repeats them behind a "|".
  assert_equals "2" "$(printf '%s\n' "$output" | grep -v '^|' | grep -c "Set up before script")"
  assert_contains "Later file still runs" "$output"
  assert_contains "1 passed" "$output"
  assert_contains "4 failed" "$output"
  assert_contains "5 total" "$output"
}

function test_hook_failure_counts_match_in_parallel() {
  local output
  local exit_code=0
  output=$(./bashunit --parallel --detailed --skip-env-file \
    "$FIXTURES/plain_hook.sh" "$FIXTURES/guard_hook.sh" "$FIXTURES/later.sh" 2>&1) || exit_code=$?

  assert_general_error "" "" "$exit_code"
  assert_contains "1 passed" "$output"
  assert_contains "4 failed" "$output"
  assert_contains "5 total" "$output"
}

# Writes a throwaway test file whose hook $1 runs $2 (a failing assertion) and
# echoes its path.
#
# The file is assembled with printf, not a heredoc, on purpose: bashunit's own
# duplicate-test-function scan reads *this* file as text, and a literal
# `function test_...() {` line sitting inside a heredoc here would be counted as
# a test function defined twice in this file.
function _write_failing_hook_fixture() {
  local hook="$1"
  local hook_body="$2"
  local name="$3"
  local kw="function"
  local dir
  dir="$(bashunit::temp_dir)"

  {
    printf '#!/usr/bin/env bash\n\n'
    printf '%s %s() {\n  %s\n}\n\n' "$kw" "$hook" "$hook_body"
    printf '%s test_placeholder() {\n  assert_same "1" "1"\n}\n' "$kw"
  } >"$dir/$name"

  echo "$dir/$name"
}

# An assertion that fails inside `set_up` runs without a test function on the call stack, but
# the title says which test failed.
function test_assertion_failing_in_set_up_is_labelled_with_the_name_of_the_test() {
  local fixture
  fixture="$(_write_failing_hook_fixture set_up \
    'assert_same "expected-from-hook" "actual-from-hook"' "label_fallback_test.sh")"

  local output
  local exit_code=0
  output=$(./bashunit --no-parallel --detailed --no-color --skip-env-file \
    "$fixture" 2>&1) || exit_code=$?

  assert_general_error "" "" "$exit_code"
  assert_contains "Failed: Placeholder" "$output"
  assert_contains "expected-from-hook" "$output"
}

# In a hook of the file there is no test, so the label is the assertion. Some report their
# failure through more functions of bashunit than the others.
# @data_provider provide_assertions_with_more_functions
function test_an_assertion_failing_in_a_hook_of_the_file_is_labelled_with_its_own_name() {
  local fixture
  fixture="$(_write_failing_hook_fixture set_up_before_script "$1" "label_test.sh")"

  local output
  local exit_code=0
  output=$(./bashunit --no-parallel --detailed --no-color --skip-env-file \
    "$fixture" 2>&1) || exit_code=$?

  assert_general_error "" "" "$exit_code"
  assert_contains "Failed: $2" "$output"
  assert_not_contains "Bashunit::" "$output"
}

function provide_assertions_with_more_functions() {
  bashunit::data_set 'assert_same "a" "b"' "Assert same"
  bashunit::data_set 'assert_arrays_equal "a" -- "b"' "Assert arrays equal"
  bashunit::data_set 'assert_have_been_called_with no_spy "a"' "Assert have been called with"
  bashunit::data_set 'assert_date_equals "no date" "2024-01-01"' "Assert date equals"
}

# Arguments: $1 - the hook that fails (or none), $2 - how
function _run_hook_commands() {
  LOG="$(bashunit::temp_file)" HOOK_STATUS=0
  HOOK_OUTPUT=$(LOG="$LOG" FAILING_HOOK="$1" HOW="$2" NO_COLOR=1 run_bashunit --no-parallel --detailed \
    "${3:-tests/acceptance/fixtures/test_bashunit_hook_commands.sh}" 2>&1) || HOOK_STATUS=$?
}

function test_a_hook_can_handle_a_failed_command_substitution() {
  _run_hook_commands none none

  assert_same 0 "$HOOK_STATUS"
  assert_same "set_up_before_script: default, default, fallback, status 1
set_up: default, default, fallback, status 1
test
tear_down: default, default, fallback, status 1
tear_down_after_script: default, default, fallback, status 1" "$(cat "$LOG")"
}

# @data_provider provide_hooks_and_failures
function test_a_hook_ends_at_the_command_that_fails() {
  _run_hook_commands "$1" "$2"

  assert_same 1 "$HOOK_STATUS"
  assert_not_contains "went on" "$(cat "$LOG")"
  assert_contains "$1: default, default, fallback, status 1" "$(cat "$LOG")"
  assert_contains "Hook '$1' failed with exit code 3" "$HOOK_OUTPUT"
}

# @data_provider provide_hooks
function test_a_hook_ends_at_a_failed_assertion_with_errexit() {
  local fixture
  fixture="$(bashunit::temp_dir)/errexit_test.sh"
  { echo "# bashunit: errexit" && cat tests/acceptance/fixtures/test_bashunit_hook_commands.sh; } >"$fixture"

  _run_hook_commands "$1" assertion "$fixture"

  assert_same 1 "$HOOK_STATUS"
  assert_not_contains "went on" "$(cat "$LOG")"
  assert_contains "but got  " "$HOOK_OUTPUT"
}

function test_a_hook_with_its_own_errexit_does_not_end_the_run() {
  local dir hook output
  dir="$(bashunit::temp_dir)"
  for hook in set_up_before_script set_up tear_down tear_down_after_script; do
    printf 'function %s() { set -euo pipefail; false; echo "%s"; }\nfunction test_%s() { assert_same 1 1; }\n' \
      "$hook" "went on" "$hook" >"$dir/${hook}_test.sh"
  done
  echo 'function test_last() { assert_same 1 1; }' >"$dir/zz_test.sh"

  output=$(NO_COLOR=1 run_bashunit --no-parallel --detailed "$dir" 2>&1) || true

  assert_not_contains "went on" "$output"
  assert_contains "✓ Passed: Last" "$output"
  assert_contains "2 passed, 4 failed, 6 total" "$output"
}

function provide_hooks() {
  bashunit::data_set set_up_before_script
  bashunit::data_set set_up
  bashunit::data_set tear_down
  bashunit::data_set tear_down_after_script
}

# Such as "rm" behind a "cd" that failed. Bash 3.0 and 3.1 have no trap in subshells.
# @data_provider provide_hooks
function test_a_subshell_of_a_hook_ends_at_the_command_that_fails() {
  bashunit::skip_if '((BASH_VERSINFO[0] * 100 + BASH_VERSINFO[1] < 302))' "needs Bash 3.2"

  _run_hook_commands "$1" subshell

  assert_not_contains "behind the failure" "$(cat "$LOG")"
}

# Bash before 4.4 takes such a process for the shell of the hook, which then ran everything
# behind the hook a second time.
# @data_provider provide_processes
function test_a_failed_process_substitution_does_not_end_a_hook() {
  _run_hook_commands none "$1"

  assert_same 0 "$HOOK_STATUS"
  assert_same "set_up_before_script: read one
set_up: read one
test
tear_down: read one
tear_down_after_script: read one" "$(grep "read\|test$" "$LOG")"
  assert_contains "1 passed, 1 total" "$HOOK_OUTPUT"
}

function provide_processes() {
  bashunit::data_set processes
  bashunit::data_set processes_without_programs
}

function provide_hooks_and_failures() {
  local hook
  for hook in set_up_before_script set_up tear_down tear_down_after_script; do
    bashunit::data_set "$hook" substitution
    bashunit::data_set "$hook" helper
    bashunit::data_set "$hook" loop
    bashunit::data_set "$hook" output
  done
}
