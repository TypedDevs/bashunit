#!/usr/bin/env bash
set -euo pipefail

# A path is data. A trap runs its text as code, so a path in it could run a command. In CI,
# whoever adds a file to a branch chooses its name.

function set_up_before_script() {
  BASHUNIT_BIN="$(pwd)/bashunit"
}

function set_up() {
  WORKDIR="$(bashunit::temp_dir hostile_path)"
  mkdir -p "$WORKDIR/tests"
}

# `touch INJECTED` is relative, so the marker would land in the run's cwd.
function test_a_backtick_in_a_test_path_is_not_executed() {
  local nasty="$WORKDIR/tests/x\`touch INJECTED\`y_test.sh"
  printf 'function test_probe() { assert_same "1" "1"; }\n' >"$nasty"

  (cd "$WORKDIR" && "$BASHUNIT_BIN" --no-parallel --skip-env-file tests/) >/dev/null 2>&1 || true

  assert_file_not_exists "$WORKDIR/INJECTED"
}

function test_a_dollar_paren_in_a_test_path_is_not_executed() {
  local nasty="$WORKDIR/tests/x\$(touch INJECTED2)y_test.sh"
  printf 'function test_probe2() { assert_same "1" "1"; }\n' >"$nasty"

  (cd "$WORKDIR" && "$BASHUNIT_BIN" --no-parallel --skip-env-file tests/) >/dev/null 2>&1 || true

  assert_file_not_exists "$WORKDIR/INJECTED2"
}

function test_a_backtick_in_a_test_path_is_not_executed_in_parallel() {
  local nasty="$WORKDIR/tests/x\`touch INJECTED3\`y_test.sh"
  printf 'function test_probe3() { assert_same "1" "1"; }\n' >"$nasty"

  (cd "$WORKDIR" && "$BASHUNIT_BIN" --parallel --skip-env-file tests/) >/dev/null 2>&1 || true

  assert_file_not_exists "$WORKDIR/INJECTED3"
}

# The test also has to run, with its whole path.
function test_a_test_in_a_hostile_path_still_runs_its_assertions() {
  local nasty="$WORKDIR/tests/x\`echo hi\`y_test.sh"
  printf 'function test_counts() { assert_same "a" "b"; }\n' >"$nasty"

  local output
  output=$(cd "$WORKDIR" && "$BASHUNIT_BIN" --no-parallel --skip-env-file tests/ 2>&1) || true

  assert_contains "1 failed" "$output"
  assert_not_contains "risky" "$output"
}
