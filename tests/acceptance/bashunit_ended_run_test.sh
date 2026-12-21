#!/usr/bin/env bash
set -euo pipefail

# A test file's top level and its file hooks run in the runner's own shell, so
# an `exit` or an ERR trap there reaches the runner itself.

function set_up() {
  DIR="$(bashunit::temp_dir ended_run)"
  printf '#!/usr/bin/env bash\necho "usage: deploy <env>"\nexit 0\n' >"$DIR/deploy.sh"
  printf 'function %s() { assert_same 1 2; }\n' test_later_failure >"$DIR/z_later_test.sh"
}

function _run() {
  STATUS=0
  OUTPUT=$(./bashunit --skip-env-file --no-color "$@" 2>&1) || STATUS=$?
}

function provide_modes() {
  bashunit::data_set --no-parallel
  bashunit::data_set --parallel
}

# @data_provider provide_modes
function test_an_exit_while_loading_a_file_fails_the_run() {
  printf 'source "%s/deploy.sh"\nfunction %s() { assert_same 1 1; }\n' "$DIR" test_loaded >"$DIR/a_test.sh"

  _run "$1" "$DIR/a_test.sh" "$DIR/z_later_test.sh"

  assert_same 1 "$STATUS"
  assert_contains "the run stopped while loading '$DIR/a_test.sh'" "$OUTPUT"
}

# @data_provider provide_modes
function test_an_exit_in_set_up_before_script_fails_the_run_and_shows_its_output() {
  printf 'function %s() { source "%s/deploy.sh"; }\nfunction %s() { assert_same 1 1; }\n' \
    set_up_before_script "$DIR" test_hooked >"$DIR/a_test.sh"

  _run "$1" "$DIR/a_test.sh" "$DIR/z_later_test.sh"

  assert_same 1 "$STATUS"
  assert_contains "the run stopped while running set_up_before_script in '$DIR/a_test.sh'" "$OUTPUT"
  assert_contains "usage: deploy <env>" "$OUTPUT"
}

function test_an_exit_in_tear_down_after_script_fails_a_sequential_run() {
  printf 'function %s() { exit 0; }\nfunction %s() { assert_same 1 1; }\n' \
    tear_down_after_script test_torn_down >"$DIR/a_test.sh"

  _run --no-parallel "$DIR/a_test.sh" "$DIR/z_later_test.sh"

  assert_same 1 "$STATUS"
  assert_contains "the run stopped while running tear_down_after_script in '$DIR/a_test.sh'" "$OUTPUT"
}

# Only the file's worker ends there, so the hook fails and the run goes on.
function test_an_exit_in_tear_down_after_script_is_a_failed_hook_in_parallel() {
  printf 'function %s() { exit 0; }\nfunction %s() { assert_same 1 1; }\n' \
    tear_down_after_script test_torn_down >"$DIR/a_test.sh"
  printf 'function %s() { assert_same 1 1; }\n' test_healthy >"$DIR/b_test.sh"

  _run --parallel "$DIR/a_test.sh" "$DIR/b_test.sh"

  assert_same 1 "$STATUS"
  assert_contains "Tear down after script" "$OUTPUT"
  assert_contains "2 passed, 1 failed, 3 total" "$OUTPUT"
}

function test_a_non_zero_exit_while_loading_keeps_its_status() {
  printf 'exit 42\nfunction %s() { assert_same 1 1; }\n' test_status >"$DIR/a_test.sh"

  _run --no-parallel "$DIR/a_test.sh"

  assert_same 42 "$STATUS"
  assert_contains "the run stopped while loading '$DIR/a_test.sh'" "$OUTPUT"
}

function test_a_failing_command_under_errexit_while_loading_is_reported() {
  printf 'set -e\ncat "%s/missing"\nfunction %s() { assert_same 1 1; }\n' "$DIR" test_errexit >"$DIR/a_test.sh"

  _run --no-parallel "$DIR/a_test.sh"

  assert_same 1 "$STATUS"
  assert_contains "the run stopped while loading '$DIR/a_test.sh'" "$OUTPUT"
  assert_contains "missing" "$OUTPUT"
}

function test_an_exit_while_listing_or_benchmarking_fails_the_run() {
  printf 'exit 0\nfunction %s() { assert_same 1 1; }\n' test_listed >"$DIR/a_test.sh"
  printf 'exit 0\nfunction %s() { :; }\n' bench_listed >"$DIR/a_bench.sh"

  _run --list "$DIR/a_test.sh" "$DIR/z_later_test.sh"
  assert_same 1 "$STATUS"
  assert_contains "the run stopped while loading '$DIR/a_test.sh'" "$OUTPUT"

  _run bench "$DIR/a_bench.sh"
  assert_same 1 "$STATUS"
}

function test_a_file_that_prints_while_loading_still_runs() {
  printf 'echo "loading helpers"\n' >"$DIR/lib.sh"
  printf 'source "%s/lib.sh"\nfunction %s() { assert_same 1 1; }\n' "$DIR" test_after_output >"$DIR/a_test.sh"

  _run --no-parallel "$DIR/a_test.sh"

  assert_same 0 "$STATUS"
  assert_contains "1 passed, 1 total" "$OUTPUT"
}

# The runner must not keep a copy of stderr open while a hook runs: a server the
# hook starts would inherit it, and a caller reading that pipe would wait.
function test_a_process_left_by_a_file_hook_does_not_hold_the_output_open() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Background processes are slow to start under Git Bash" && return
  fi
  printf 'function %s() { sleep 30 & }\nfunction %s() { assert_same 1 1; }\n' \
    set_up_before_script test_served >"$DIR/a_test.sh"

  local started=$SECONDS
  _run --no-parallel "$DIR/a_test.sh"

  assert_same 0 "$STATUS"
  assert_less_than 25 "$((SECONDS - started))"
}

# --- ERR traps ----------------------------------------------------------------

# @data_provider provide_modes
function test_an_err_trap_in_a_file_does_not_fire_on_the_runners_commands() {
  printf 'set -E\ntrap "exit 1" ERR\nfunction %s() { assert_same 1 1; }\n' test_trapped >"$DIR/a_test.sh"

  _run "$1" --test-timeout 20 "$DIR/a_test.sh"

  assert_same 0 "$STATUS"
  assert_contains "1 passed, 1 total" "$OUTPUT"
}

# @data_provider provide_modes
function test_an_err_trap_ends_with_its_file() {
  printf 'set -E\ntrap "exit 1" ERR\nfunction %s() { assert_same 1 1; }\n' test_trapped >"$DIR/a_test.sh"
  printf 'function %s() {\n  grep -q nothing /dev/null\n  assert_same 1 "$?"\n}\n' test_untrapped >"$DIR/b_test.sh"

  _run "$1" "$DIR/a_test.sh" "$DIR/b_test.sh"

  assert_same 0 "$STATUS"
  assert_contains "2 passed, 2 total" "$OUTPUT"
}

function test_an_err_trap_still_covers_its_own_test_bodies() {
  printf 'set -E\ntrap '\''echo "trapped in $FUNCNAME" >>"%s/log"'\'' ERR\n' "$DIR" >"$DIR/a_test.sh"
  printf 'function %s() {\n  false\n  assert_same 1 1\n}\n' test_trapped >>"$DIR/a_test.sh"

  _run --no-parallel "$DIR/a_test.sh"

  assert_same 0 "$STATUS"
  assert_same "trapped in test_trapped" "$(cat "$DIR/log")"
}

function test_a_bootstrap_err_trap_covers_every_file() {
  printf 'set -E\ntrap '\''echo "$FUNCNAME" >>"%s/log"'\'' ERR\n' "$DIR" >"$DIR/bootstrap.sh"
  printf 'function %s() {\n  false\n  assert_same 1 1\n}\n' test_first_file >"$DIR/a_test.sh"
  printf 'function %s() {\n  false\n  assert_same 1 1\n}\n' test_second_file >"$DIR/b_test.sh"

  _run --no-parallel --env "$DIR/bootstrap.sh" "$DIR/a_test.sh" "$DIR/b_test.sh"

  assert_same 0 "$STATUS"
  assert_same $'test_first_file\ntest_second_file' "$(cat "$DIR/log")"
}
