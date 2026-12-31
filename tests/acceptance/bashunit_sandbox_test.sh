#!/usr/bin/env bash

# Nothing stopped a test from reaching a real command: a typo in a mock name
# means the test hits the network and passes, slowly and differently in CI.

function set_up_before_script() {
  FIXTURE="tests/acceptance/fixtures/test_bashunit_sandbox.sh"
}

function set_up() {
  # A real executable named like the thing a test should never reach for real.
  PROBE_DIR="$(bashunit::temp_dir)/probe_bin"
  mkdir -p "$PROBE_DIR"
  printf '#!/usr/bin/env bash\necho "the real command ran"\n' >"$PROBE_DIR/bashunit_sandbox_probe"
  chmod +x "$PROBE_DIR/bashunit_sandbox_probe"
  PROBE_LOG="$(bashunit::temp_file)"
  : >"$PROBE_LOG"
  export SANDBOX_PROBE_LOG="$PROBE_LOG"
}

function run_fixture() { # $1 = extra flags, $2 = filter
  # shellcheck disable=SC2086
  PATH="$PROBE_DIR:$PATH" NO_COLOR=1 run_bashunit --no-parallel $1 \
    --filter "$2" "$FIXTURE" 2>&1 || true
}

function test_an_unmocked_command_fails_the_test_naming_it() {
  local output
  output=$(run_fixture "--sandbox" "test_sandbox_calls_an_unmocked_command")

  assert_contains "bashunit_sandbox_probe" "$output"
  assert_contains "1 failed" "$output"
  assert_empty "$(cat "$PROBE_LOG")"
}

function test_a_mocked_command_passes_under_sandbox() {
  local output
  output=$(run_fixture "--sandbox" "test_sandbox_calls_a_mocked_command")

  assert_contains "1 passed" "$output"
}

function test_an_allowed_command_passes_under_sandbox() {
  local output
  output=$(run_fixture "--sandbox --sandbox-allow bashunit_sandbox_probe" \
    "test_sandbox_calls_an_unmocked_command")

  assert_contains "the real command ran" "$(cat "$PROBE_LOG")"
  assert_contains "1 passed" "$output"
}

# They need ls, diff and jq, which are not in the list of allowed commands.
function test_assertions_work_under_sandbox() {
  local dir output
  dir="$(bashunit::temp_dir)"
  cat >"$dir/a_test.sh" <<'TEST'
function test_folder() {
  local folder
  folder="$(bashunit::temp_dir)"
  assert_is_directory_empty "$folder"
  : >"$folder/file"
  assert_is_directory_not_empty "$folder"
  assert_files_equals "$folder/file" "$folder/file"
}
function test_json() { assert_json_equals '{"a":1}' '{ "a": 1 }'; }
function test_full_folder() {
  local folder
  folder="$(bashunit::temp_dir)"
  : >"$folder/file"
  assert_is_directory_empty "$folder"
}
TEST

  output=$(NO_COLOR=1 run_bashunit --no-parallel --sandbox "$dir/a_test.sh" 2>&1) || true

  assert_contains "✓ Passed: Folder" "$output"
  assert_contains "✗ Failed: Full folder" "$output"
  assert_not_contains "✗ Failed: Json" "$output"
  assert_not_contains "Sandbox:" "$output"
}

function test_builtins_are_unaffected_by_the_sandbox() {
  local output
  output=$(run_fixture "--sandbox" "test_sandbox_uses_builtins_only")

  assert_contains "1 passed" "$output"
}

function test_unmocking_puts_the_command_back_behind_the_sandbox() {
  local output
  output=$(run_fixture "--sandbox" "test_sandbox_after_unmock")

  assert_contains "1 failed" "$output"
  assert_empty "$(cat "$PROBE_LOG")"
}

function test_without_the_flag_the_command_runs_for_real() {
  local output
  output=$(run_fixture "" "test_sandbox_calls_an_unmocked_command")

  assert_contains "the real command ran" "$(cat "$PROBE_LOG")"
  assert_contains "1 passed" "$output"
}

function test_the_sandbox_holds_under_parallel() {
  local output
  output=$(PATH="$PROBE_DIR:$PATH" NO_COLOR=1 run_bashunit --parallel \
    --sandbox --filter "test_sandbox_calls_an_unmocked_command" "$FIXTURE" 2>&1 || true)

  assert_contains "1 failed" "$output"
  assert_empty "$(cat "$PROBE_LOG")"
}

# The framework itself must keep working: its own suite is full of tests that
# use assertions, temp files, snapshots and hooks.
function test_the_framework_is_not_sandboxed_against_itself() {
  local output
  output=$(NO_COLOR=1 run_bashunit --no-parallel --sandbox \
    tests/acceptance/fixtures/test_bashunit_when_a_test_passes.sh 2>&1 || true)

  assert_contains "4 passed" "$output"
  assert_not_contains "failed" "$output"
}

function test_an_invalid_sandbox_allow_value_is_rejected() {
  local ec=0
  local output
  output=$(NO_COLOR=1 run_bashunit --no-parallel --sandbox \
    --sandbox-allow "curl;rm -rf" "$FIXTURE" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "invalid --sandbox-allow value" "$output"
}

# A child process inherits the narrowed PATH, so an unmocked command is not
# merely unreported there -- it is unresolvable. That is what makes
# `sh -c 'curl …'` useless as an escape off Windows.
#
# It holds because the sandbox *replaces* PATH rather than prepending to it.
# Verified by mutation: prepending the sandbox dir instead fails this test and
# nothing else. (Dropping the `export` does not -- PATH is exported already.)
function test_a_child_process_cannot_resolve_an_unmocked_command() {
  # Windows is the documented exception: narrowing PATH is not workable under
  # Git Bash, so a command reached from a child process is *not* blocked there.
  # docs/test-doubles.md says so, and ADR-012 records the mechanism.
  if bashunit::check_os::is_windows; then
    bashunit::skip "a child process is not sandboxed under Git Bash" && return
  fi

  local output
  output=$(run_fixture "--sandbox" "test_sandbox_child_process_cannot_resolve_the_command")

  assert_contains "1 passed" "$output"
  # `command -v` printed nothing: the child could not find it.
  assert_empty "$(cat "$PROBE_LOG")"
}

# The documented limitation. Pinned so it stays a deliberate boundary: an
# absolute path bypasses PATH, so the sandbox cannot see it.
function test_an_absolute_path_bypasses_the_sandbox_as_documented() {
  local output
  SANDBOX_PROBE_ABS="$PROBE_DIR/bashunit_sandbox_probe"
  export SANDBOX_PROBE_ABS
  output=$(run_fixture "--sandbox" "test_sandbox_absolute_path_is_not_blocked")

  assert_contains "1 passed" "$output"
  assert_contains "the real command ran" "$(cat "$PROBE_LOG")"
}

# Every parallel test forks with the same counter, so the counter alone named one
# file for all of them and the blocked command of one test failed another.
function test_each_parallel_test_has_its_own_violation_file() {
  local names
  names=$(
    _BASHUNIT_SANDBOX_DIR="$(bashunit::temp_dir)"
    for ordinal in 1 2; do
      (
        _BASHUNIT_RUNNER_RESULT_ORDINAL=$ordinal
        BASHUNIT_SANDBOX=true bashunit::sandbox::begin_test
        echo "$_BASHUNIT_SANDBOX_VIOLATION_FILE"
      )
    done
  )

  assert_same 2 "$(printf '%s\n' "$names" | sort -u | grep -c violation)"
}

function test_a_sandbox_that_cannot_be_created_stops_the_run() {
  local env_file output status=0
  env_file="$(bashunit::temp_file env)"
  # shellcheck disable=SC2016 # for the bootstrap file
  echo ': >"$_BASHUNIT_RUN_OUTPUT_DIR/sandbox"' >"$env_file"

  output=$(NO_COLOR=1 ./bashunit --no-parallel --env "$env_file" --sandbox "$FIXTURE" 2>&1) || status=$?

  assert_same 1 "$status"
  assert_contains "Error: cannot create the folder of the sandbox" "$output"
  assert_not_contains "Passed" "$output"
}
