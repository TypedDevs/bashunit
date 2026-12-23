#!/usr/bin/env bash
set -euo pipefail

# bashunit writes a test's result when the shell of the test ends. These tests end
# it in a way that used to lose the result, and with it a failed assertion.

function set_up() {
  DIR="$(bashunit::temp_dir)"
  FIXTURE="$DIR/lost_test.sh"
}

# Arguments: $1 - the body of the test, $2 - the body of tear_down,
#            then the options of the run
function _run_body() {
  printf 'function %s() { %s; }\nfunction %s() { %s; }\n' \
    test_lost "$1" tear_down "$2" >"$FIXTURE"
  shift 2
  _run "$@"
}

function _run() {
  STATUS=0
  OUTPUT=$(./bashunit --skip-env-file --no-color "$@" "$FIXTURE" 2>&1) || STATUS=$?
  TOTALS=$(printf '%s\n' "$OUTPUT" | grep '^Tests:' | tr -s ' ')
}

function provide_runs() {
  bashunit::data_set --no-parallel
  bashunit::data_set --parallel
  bashunit::data_set --no-parallel --test-timeout 30
}

# @data_provider provide_runs
function test_a_failed_assertion_counts_when_the_test_sets_an_exit_trap() {
  _run_body "trap 'echo from the trap; : >$DIR/trapped' EXIT; assert_same expected actual" \
    ": >$DIR/torn_down" "$@"

  assert_same "1 Tests: 1 failed, 1 total" "$STATUS ${TOTALS/0 passed, /}"
  assert_contains "Expected 'expected'" "$OUTPUT"
  assert_file_exists "$DIR/trapped"
  assert_file_exists "$DIR/torn_down"
}

# @data_provider provide_runs
function test_a_test_that_sets_an_exit_trap_can_pass() {
  _run_body "trap 'echo from the trap; : >$DIR/trapped' EXIT; assert_same 1 1" \
    "echo x >>$DIR/torn_down" "$@"

  assert_same "0 Tests: 1 passed, 1 total" "$STATUS $TOTALS"
  assert_file_exists "$DIR/trapped"
  assert_same x "$(cat "$DIR/torn_down")"
}

# @data_provider provide_runs
function test_a_failed_assertion_counts_when_the_shell_is_replaced_or_exits() {
  local body
  for body in "assert_same expected actual; exec true" \
    "trap 'echo bye' EXIT; assert_same expected actual; exit 0"; do
    _run_body "$body" : "$@"

    assert_same "1 Tests: 1 failed, 1 total" "$STATUS ${TOTALS/0 passed, /}"
    assert_contains "Expected 'expected'" "$OUTPUT"
  done
}

# Nobody can tell how these ended, so they warn and do not fail.
# @data_provider provide_runs
function test_a_lost_result_without_a_failed_assertion_is_risky() {
  local body
  for body in "assert_same 1 1; exec echo replaced" "trap 'echo bye' EXIT; assert_same 1 1; exit 0"; do
    _run_body "$body" : "$@"

    assert_same "0 Tests: 1 risky, 1 total" "$STATUS ${TOTALS/0 passed, /}"
  done
}

# @data_provider provide_runs
function test_a_lost_result_names_the_exit_status() {
  _run_body "exec sh -c 'exit 4'" : "$@"

  assert_same "1 Tests: 1 failed, 1 total" "$STATUS ${TOTALS/0 passed, /}"
  assert_contains "The test ended with exit status 4 and without a result." "$OUTPUT"
}

# @data_provider provide_runs
function test_an_exit_in_tear_down_keeps_the_result() {
  _run_body "assert_same expected actual" "exit 0" "$@"
  assert_same "1 Tests: 1 failed, 1 total" "$STATUS ${TOTALS/0 passed, /}"
  assert_contains "Expected 'expected'" "$OUTPUT"

  _run_body "assert_same 1 1" "exit 0" "$@"
  assert_same "0 Tests: 1 passed, 1 total" "$STATUS $TOTALS"

  _run_body "assert_same 1 1" "exit 3" "$@"
  assert_same "1 Tests: 1 failed, 1 total" "$STATUS ${TOTALS/0 passed, /}"
  assert_contains "Hook 'tear_down' called exit with status 3" "$OUTPUT"
}

# @data_provider provide_runs
function test_an_exit_in_a_hook_keeps_what_the_hook_printed() {
  _run_body "assert_same 1 1" "echo cannot stop the server; exit 3" "$@"
  assert_same "1 Tests: 1 failed, 1 total" "$STATUS ${TOTALS/0 passed, /}"
  assert_contains $'✗ Error: Tear down\n    cannot stop the server\n' "$OUTPUT"

  _run_body "assert_same 1 1" "echo server was not running; exit 0" "$@" -vvv
  assert_same "0 Tests: 1 passed, 1 total" "$STATUS $TOTALS"
  assert_contains "server was not running" "$OUTPUT"

  printf 'function %s() { %s; }\n' set_up "echo the database is down; exit 3" test_after_exit : >"$FIXTURE"
  _run "$@"
  assert_same "1 Tests: 1 failed, 1 total" "$STATUS ${TOTALS/0 passed, /}"
  assert_contains $'✗ Error: Set up\n    the database is down\n' "$OUTPUT"

  printf 'function %s() { %s; }\n' set_up "exit 3" test_after_silent_exit : >"$FIXTURE"
  _run "$@"
  assert_contains $'✗ Error: Set up\n    Hook \'set_up\' called exit with status 3\n' "$OUTPUT"
}

# @data_provider provide_runs
function test_an_exit_trap_set_in_set_up_keeps_the_result() {
  printf 'function %s() { trap "echo bye" EXIT; }\n' set_up >"$DIR/trap.sh"
  printf 'source "%s/trap.sh"\nfunction %s() { bashunit::skip_if true; }\nfunction %s() { assert_same 1 2; }\n' \
    "$DIR" test_skipped test_failing >"$FIXTURE"

  STATUS=0
  OUTPUT=$(./bashunit --skip-env-file --no-color "$@" "$FIXTURE" 2>&1) || STATUS=$?

  assert_same 1 "$STATUS"
  assert_contains "1 skipped, 1 failed, 2 total" "$(printf '%s' "$OUTPUT" | tr -s ' ')"
}

# @data_provider provide_runs
function test_a_set_up_that_sets_an_exit_trap_and_fails_is_reported() {
  printf 'function %s() { trap "echo bye" EXIT; false; }\nfunction %s() { assert_same 1 1; }\n' \
    set_up test_never_runs >"$FIXTURE"

  STATUS=0
  OUTPUT=$(./bashunit --skip-env-file --no-color "$@" "$FIXTURE" 2>&1) || STATUS=$?

  assert_same 1 "$STATUS"
  assert_contains "Error: Set up" "$OUTPUT"
}

# A script under test often removes or stops something in its trap. With that
# command mocked, the real one must not run.
# @data_provider provide_runs
function test_an_exit_trap_of_the_test_still_has_its_mocks_and_temp_files() {
  local body='bashunit::mock rm echo mocked rm; bashunit::mock base64 echo mocked base64'
  body="$body; file=\$(bashunit::temp_file); echo content >\"\$file\""
  body="$body; trap '{ rm x; cat \"\$file\"; } >$DIR/trapped' EXIT; bashunit::set_test_title Named; assert_same 1 1"

  TMPDIR="$DIR" _run_body "$body" : "$@"

  assert_same "0 Tests: 1 passed, 1 total" "$STATUS $TOTALS"
  assert_contains "Named" "$OUTPUT"
  assert_same $'mocked rm x\ncontent' "$(cat "$DIR/trapped")"
  assert_directory_exists "$DIR/bashunit-$EUID/bashunit/tmp"
  assert_empty "$(find "$DIR/bashunit-$EUID" -type f)"
}

# @data_provider provide_runs
function test_a_killed_test_leaves_no_temp_files() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Unix process signals" && return
  fi
  # shellcheck disable=SC2016 # expands in the fixture
  TMPDIR="$DIR" _run_body 'bashunit::temp_file >/dev/null; kill -9 "$(exec sh -c '"'echo \$PPID'"')"' : "$@"

  assert_same 1 "$STATUS"
  assert_directory_exists "$DIR/bashunit-$EUID/bashunit/tmp"
  assert_empty "$(find "$DIR/bashunit-$EUID" -type f)"
}

# @data_provider provide_runs
function test_a_failing_exit_counts_when_tear_down_exits_too() {
  _run_body "assert_same 1 1; exit 4" "exit 0" "$@"

  assert_same "1 Tests: 1 failed, 1 total" "$STATUS ${TOTALS/0 passed, /}"
}

function test_a_test_that_sets_an_exit_trap_and_times_out_runs_tear_down() {
  _run_body "trap 'echo bye' EXIT; sleep 30" ": >$DIR/torn_down" --test-timeout 1

  assert_same 1 "$STATUS"
  assert_contains "timed out" "$OUTPUT"
  assert_file_exists "$DIR/torn_down"
}

# Such a test sees what its code does without a command.
# @data_provider provide_runs
function test_the_result_does_not_need_the_path_of_the_test() {
  cat >"$FIXTURE" <<'EOF'
function set_up() { readonly PATH=/none; }
function test_path_fails() { assert_same expected actual; }
function test_path_title() { bashunit::set_test_title "Own title" && assert_same 1 1; }
function test_path_skip() { bashunit::skip "no reason"; }
function test_path_todo() { bashunit::todo "write it"; }
EOF

  _run "$@"

  assert_not_contains "command not found" "$OUTPUT"
  assert_contains "✗ Failed: Path fails
    Expected 'expected'" "$OUTPUT"
  assert_contains "✓ Passed: Own title" "$OUTPUT"
  assert_contains "↷ Skipped: Path skip    no reason" "$OUTPUT"
  assert_contains "✒ Incomplete: Path todo    write it" "$OUTPUT"
  assert_same "1 Tests: 1 passed, 1 skipped, 1 incomplete, 1 failed, 4 total" "$STATUS $TOTALS"
}
