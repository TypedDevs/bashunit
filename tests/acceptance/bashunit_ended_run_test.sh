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

function _run_bench() {
  STATUS=0
  OUTPUT=$(./bashunit bench --skip-env-file --no-color "$@" 2>&1) || STATUS=$?
}

# Sends SIGTERM once the fixture has created $DIR/started, and creates $DIR/signalled then.
function _interrupt() {
  STATUS=0
  ./bashunit "$@" >"$DIR/output" 2>&1 &
  local pid=$! ticks=0
  while [ ! -f "$DIR/started" ] && [ "$ticks" -lt 200 ]; do
    sleep 0.05
    ticks=$((ticks + 1))
  done
  kill -TERM "$pid"
  : >"$DIR/signalled"
  wait "$pid" 2>/dev/null || STATUS=$?
  OUTPUT=$(cat "$DIR/output")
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

  _run_bench "$DIR/a_bench.sh"
  assert_same 1 "$STATUS"
  assert_contains "the run stopped while loading '$DIR/a_bench.sh'" "$OUTPUT"
}

function test_a_file_that_prints_while_loading_still_runs() {
  printf 'echo "loading helpers"\n' >"$DIR/lib.sh"
  printf 'source "%s/lib.sh"\nfunction %s() { assert_same 1 1; }\n' "$DIR" test_after_output >"$DIR/a_test.sh"

  _run --no-parallel "$DIR/a_test.sh"

  assert_same 0 "$STATUS"
  assert_contains "1 passed, 1 total" "$OUTPUT"
}

# With 3 to 9 in use, Bash moves the streams to other descriptors than usual.
function test_an_exit_is_reported_when_the_caller_holds_many_descriptors() {
  printf 'source "%s/deploy.sh"\n' "$DIR" >"$DIR/load_test.sh"
  printf 'function %s() { source "%s/deploy.sh"; }\nfunction %s() { assert_same 1 1; }\n' \
    set_up_before_script "$DIR" test_hooked >"$DIR/hook_test.sh"

  local kind stderr status
  for kind in load hook; do
    status=0
    stderr=$(./bashunit --skip-env-file --no-color --no-parallel "$DIR/${kind}_test.sh" 2>&1 >/dev/null \
      3</dev/null 4</dev/null 5</dev/null 6</dev/null 7</dev/null 8</dev/null 9</dev/null) || status=$?
    assert_same "$kind 1" "$kind $status"
    assert_contains "the run stopped while" "$stderr"
  done
}

# Bash runs a signal handler inside whatever it interrupted, here the hook.
# @data_provider provide_commands_with_file_hooks
function test_a_signal_during_a_file_hook_stops_the_run() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Unix process signals" && return
  fi
  local command=$1 kind=$2 file
  for file in a b; do
    printf 'function %s() {\n  echo %s >>"%s/started"\n  local i=0\n%s\n}\nfunction %s() { :; }\n' \
      set_up_before_script "$file" "$DIR" \
      '  while [ "$i" -lt 100 ]; do sleep 0.05; i=$((i + 1)); done' \
      "${kind}_signalled" >"$DIR/${file}_$kind.sh"
    printf 'function %s() { echo %s >>"%s/released"; }\n' \
      tear_down_after_script "$file" "$DIR" >>"$DIR/${file}_$kind.sh"
  done

  _interrupt "$command" --skip-env-file --no-color "$DIR/a_$kind.sh" "$DIR/b_$kind.sh"

  assert_same 1 "$STATUS"
  assert_same a "$(cat "$DIR/started")"
  assert_same a "$(cat "$DIR/released" 2>/dev/null)"
  assert_contains "Caught SIGTERM" "$OUTPUT"
  assert_not_contains "Set up before script" "$OUTPUT"
  assert_not_contains "the run stopped" "$OUTPUT"
}

function provide_commands_with_file_hooks() {
  bashunit::data_set test test
  bashunit::data_set bench bench
}

function test_an_ended_run_removes_the_coverage_data() {
  printf 'function %s() { exit 3; }\nfunction %s() { assert_same 1 1; }\n' \
    set_up_before_script test_covered >"$DIR/a_test.sh"
  mkdir "$DIR/tmp"

  TMPDIR="$DIR/tmp" _run --no-parallel --coverage --coverage-paths "$DIR" "$DIR/a_test.sh"

  assert_same 3 "$STATUS"
  assert_directory_exists "$DIR/tmp/bashunit-$EUID/bashunit/tmp"
  assert_empty "$(find "$DIR/tmp" -type f)"
}

# @data_provider provide_options_that_need_files
function test_an_interrupted_run_leaves_no_files() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Unix process signals" && return
  fi
  printf 'function %s() { assert_exec ": >\\"%s/started\\"; sleep 20"; }\n' test_long "$DIR" >"$DIR/a_test.sh"
  mkdir "$DIR/tmp"

  # shellcheck disable=SC2086 # Several options.
  TMPDIR="$DIR/tmp" _interrupt --skip-env-file --no-color $1 "$DIR/a_test.sh"

  assert_contains "Caught SIGTERM" "$OUTPUT"
  assert_empty "$(find "$DIR/tmp" -type f)"
}

function provide_options_that_need_files() {
  bashunit::data_set "--no-parallel"
  bashunit::data_set "--no-parallel --test-timeout 20"
  bashunit::data_set "--parallel --test-timeout 20"
  bashunit::data_set "--no-parallel --coverage --coverage-paths src/util"
  bashunit::data_set "--parallel --coverage --coverage-paths src/util"
}

# @data_provider provide_modes
function test_a_failed_assertion_in_a_file_hook_fails_the_run() {
  local hook
  for hook in set_up_before_script tear_down_after_script; do
    printf 'function %s() { assert_same expected actual; }\nfunction %s() { assert_same 1 1; }\n' \
      "$hook" test_asserted >"$DIR/a_test.sh"

    _run "$1" "$DIR/a_test.sh"

    assert_same "$hook 1" "$hook $STATUS"
    assert_contains "1 failed" "$OUTPUT"
    assert_contains "expected" "$OUTPUT"
  done
}

# @data_provider provide_modes
function test_a_failed_assertion_outside_any_function_fails_the_run() {
  printf 'assert_same expected_load actual\nfunction %s() { assert_same 1 1; }\n' test_a >"$DIR/a_test.sh"
  printf 'assert_same expected_next actual\nfunction %s() { assert_same 1 1; }\n' test_b >"$DIR/b_test.sh"
  printf 'assert_same 1 1\nfunction %s() { assert_same 1 1; }\n' test_c >"$DIR/c_test.sh"

  _run "$1" "$DIR/a_test.sh" "$DIR/b_test.sh" "$DIR/c_test.sh"

  assert_same 1 "$STATUS"
  assert_contains "expected_load" "$OUTPUT"
  assert_contains "expected_next" "$OUTPUT"
  assert_contains "1 passed, 2 failed" "$OUTPUT"
  assert_contains "An assertion outside its functions failed" "$OUTPUT"
}

function test_a_failed_assertion_while_loading_a_bench_file_fails_the_run() {
  printf 'assert_same expected_load actual\nfunction %s() { :; }\n' bench_a >"$DIR/a_bench.sh"

  _run_bench "$DIR/a_bench.sh"

  assert_same 1 "$STATUS"
  assert_contains "expected_load" "$OUTPUT"
}

# Setup was interrupted before it created the folder. Going on after the failed
# `cd` would run the rest of the teardown, such as an `rm`, in the wrong one.
# @data_provider provide_interrupted_phases
function test_an_interrupted_run_stops_the_teardown_at_a_failing_command() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Unix process signals" && return
  fi
  local mode=$1 hook=$2
  printf 'function %s() { cd "%s/missing"; : >"%s/unsafe"; }\n' \
    tear_down_after_script "$DIR" "$DIR" >"$DIR/a_test.sh"
  printf 'function %s() {\n  : >"%s/started"\n  local i=0\n%s\n}\n' "$hook" "$DIR" \
    '  while [ "$i" -lt 100 ]; do sleep 0.05; i=$((i + 1)); done' >>"$DIR/a_test.sh"
  if [ "$hook" = set_up_before_script ]; then
    printf 'function %s() { :; }\n' test_never_started >>"$DIR/a_test.sh"
  fi

  _interrupt "$mode" --skip-env-file --no-color "$DIR/a_test.sh"

  assert_not_same 0 "$STATUS"
  assert_file_exists "$DIR/started"
  assert_file_not_exists "$DIR/unsafe"
}

function provide_interrupted_phases() {
  bashunit::data_set --no-parallel set_up_before_script
  bashunit::data_set --no-parallel test_interrupted
  bashunit::data_set --parallel test_interrupted
}

# Interrupts a file that has started two servers.
# Arguments: $1 - the mode, $2 - the body of its tear_down_after_script
function _interrupt_with_servers() {
  {
    printf 'function %s() {\n  sleep 30 & SERVER=$!\n  sleep 30 & echo "$SERVER $!" >"%s/pids"\n}\n' \
      set_up_before_script "$DIR"
    printf 'function %s() { %s; : >"%s/torn_down"; }\n' tear_down_after_script "$2" "$DIR"
    printf 'function %s() { : >"%s/started"; sleep 30; }\n' test_with_a_server "$DIR"
  } >"$DIR/a_test.sh"

  _interrupt "$1" --skip-env-file --no-color "$DIR/a_test.sh"
}

# The ps of Alpine cannot look for one process.
function _servers_left() {
  ps -e -o pid= -o stat= | awk -v pids=" $(tr '\n' ' ' <"$DIR/pids") " '
    index(pids, " " $1 " ") && $2 !~ /^Z/'
}

# As in a normal run, the teardown finds what the file has started. When the run had stopped the
# server first, `kill` failed and ended the hook.
# @data_provider provide_modes
function test_an_interrupted_run_leaves_a_server_to_the_teardown_of_its_file() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Unix process signals" && return
  fi

  _interrupt_with_servers "$1" 'kill "$SERVER"'

  assert_same 1 "$STATUS"
  assert_file_exists "$DIR/torn_down"
  assert_not_contains "Tear down after script" "$OUTPUT"
  # The run stops the other one.
  assert_empty "$(_servers_left)"
}

# In a parallel run, the test has it as a child, and the worker of the file stops it.
# @data_provider provide_modes
function test_an_interrupted_run_stops_what_ignores_its_signal() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Unix process signals" && return
  fi
  local stubborn="bash -c 'trap \"\" TERM; echo \$\$ >>\"$DIR/pids\"; while :; do sleep 0.1; done' &"
  {
    printf 'function %s() { %s\n}\n' set_up_before_script "$stubborn"
    printf 'function %s() { %s\n' test_with_a_stubborn_child "$stubborn"
    printf '  while [ "$(wc -l <"%s")" -lt 2 ]; do sleep 0.05; done\n' "$DIR/pids"
    printf '  : >"%s"; sleep 30\n}\n' "$DIR/started"
  } >"$DIR/a_test.sh"

  _interrupt "$1" --skip-env-file --no-color "$DIR/a_test.sh"

  assert_same 1 "$STATUS"
  assert_empty "$(_servers_left)"
}

function test_an_interrupted_run_stops_a_server_that_the_teardown_waits_for() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Unix process signals" && return
  fi

  _interrupt_with_servers --no-parallel 'wait'

  assert_same 1 "$STATUS"
  assert_file_exists "$DIR/torn_down"
  assert_empty "$(_servers_left)"
}

# @data_provider provide_modes
function test_an_interrupted_run_stops_a_server_when_the_teardown_exits() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Unix process signals" && return
  fi

  _interrupt_with_servers "$1" 'exit 1'

  assert_same 1 "$STATUS"
  assert_empty "$(_servers_left)"
}

# The run must not forget the signal together with its scratch folder.
function test_an_interrupted_run_stops_a_server_when_a_test_deleted_the_scratch_folder() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Unix process signals" && return
  fi
  {
    printf 'function %s() { sleep 30 & echo "$!" >"%s/pids"; }\n' set_up_before_script "$DIR"
    printf 'function %s() { exit 1; }\n' tear_down_after_script
    printf 'function %s() { rm -rf "${_BASHUNIT_RUN_OUTPUT_DIR:?}"; : >"%s/started"; sleep 30; }\n' \
      test_deletes_the_scratch_folder "$DIR"
  } >"$DIR/a_test.sh"

  _interrupt --no-parallel --skip-env-file --no-color "$DIR/a_test.sh"

  assert_same 1 "$STATUS"
  assert_empty "$(_servers_left)"
}

# @data_provider provide_modes
function test_an_interrupted_run_stops_what_ignores_its_signal_when_the_teardown_exits() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Unix process signals" && return
  fi
  {
    printf 'function %s() {\n' set_up_before_script
    printf "  bash -c 'trap \"\" TERM; echo \$\$ >\"%s\"; while :; do sleep 0.1; done' &\n" "$DIR/pids"
    printf '  while [ ! -s "%s" ]; do sleep 0.05; done\n}\n' "$DIR/pids"
    printf 'function %s() { exit 1; }\n' tear_down_after_script
    printf 'function %s() { : >"%s/started"; sleep 30; }\n' test_with_a_stubborn_server "$DIR"
  } >"$DIR/a_test.sh"

  _interrupt "$1" --skip-env-file --no-color "$DIR/a_test.sh"

  assert_same 1 "$STATUS"
  assert_empty "$(_servers_left)"
  kill -KILL "$(cat "$DIR/pids")" 2>/dev/null || true
}

# @data_provider provide_modes
function test_a_signal_during_the_file_teardown_lets_it_finish_once() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Unix process signals" && return
  fi
  {
    printf 'function %s() {\n  echo releasing >>"%s/log"\n  : >"%s/started"\n' \
      tear_down_after_script "$DIR" "$DIR"
    # Not for a fixed time, because the signal can be late on a busy machine.
    printf '  local i=0\n  while [ ! -f "%s/signalled" ] && [ "$i" -lt 200 ]; do sleep 0.05; i=$((i + 1)); done\n' \
      "$DIR"
    printf '  sleep 0.1; echo released >>"%s/log"\n}\n' "$DIR"
  } >"$DIR/a_test.sh"
  printf 'function %s() { assert_same 1 1; }\n' test_before_teardown >>"$DIR/a_test.sh"

  _interrupt "$1" --skip-env-file --no-color "$DIR/a_test.sh" "$DIR/z_later_test.sh"

  assert_same 1 "$STATUS"
  assert_same $'releasing\nreleased' "$(cat "$DIR/log")"
  assert_contains "Caught SIGTERM" "$OUTPUT"
}

# Without it, a signal between the last test and the teardown lost the teardown.
function test_a_worker_owes_the_file_teardown_until_it_runs() {
  printf 'function %s() { echo "owed: ${_BASHUNIT_FILE_TEARDOWN_PENDING##*/}" >"%s/log"; }\n' \
    tear_down_after_script "$DIR" >"$DIR/a_test.sh"
  printf 'function %s() { assert_same 1 1; }\n' test_before_teardown >>"$DIR/a_test.sh"

  _run --parallel "$DIR/a_test.sh"

  assert_same 0 "$STATUS"
  assert_same "owed: a_test.sh" "$(cat "$DIR/log")"
}

# The run then waits for the files that are still running. A signal must end that
# wait, whether it arrives while the teardown runs or after its `exit`.
# @data_provider provide_moments
function test_a_signal_stops_a_run_that_a_teardown_ended() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Unix process signals" && return
  fi
  # The signal can come before the first beat on a busy machine.
  : >"$DIR/beats"
  local in_teardown=":" in_test=":"
  if [ "$1" = during_teardown ]; then
    in_teardown=": >\"$DIR/started\"; sleep 0.5"
  else
    in_test="if grep -q 'the run stopped' \"$DIR/output\"; then : >\"$DIR/started\"; fi"
  fi
  {
    printf 'function %s() {\n  local i=0\n  while [ "$i" -lt 200 ]; do\n' test_slow
    printf '    sleep 0.05; echo x >>"%s/beats"; %s; i=$((i + 1))\n  done\n}\n' "$DIR" "$in_test"
  } >"$DIR/a_test.sh"
  printf 'function %s() { false; }\nfunction %s() { %s; exit 0; }\nfunction %s() { :; }\n' \
    set_up_before_script tear_down_after_script "$in_teardown" test_never_runs >"$DIR/b_test.sh"

  _interrupt --parallel --skip-env-file --no-color "$DIR/a_test.sh" "$DIR/b_test.sh"
  local beats
  beats=$(wc -l <"$DIR/beats")
  sleep 0.5

  assert_file_exists "$DIR/started"
  assert_same 1 "$STATUS"
  assert_contains "Caught SIGTERM" "$OUTPUT"
  assert_same "$beats" "$(wc -l <"$DIR/beats")"
}

function provide_moments() {
  bashunit::data_set during_teardown
  bashunit::data_set after_teardown
}

# A script that the hook sources can leave `set -e` on in the shell of the run.
# A parallel run lost the failing test and passed.
# @data_provider provide_modes
function test_strict_options_of_a_file_hook_do_not_end_the_run() {
  printf 'function %s() { set -euo pipefail; }\nfunction %s() { return 5; }\nfunction %s() { assert_same 1 1; }\n' \
    set_up_before_script test_a_ends_with_a_status test_b_runs_too >"$DIR/a_test.sh"

  _run "$1" --strict "$DIR/a_test.sh"

  assert_same 1 "$STATUS"
  assert_contains "1 passed, 1 failed, 2 total" "$OUTPUT"
}

# @data_provider provide_modes
function test_a_signal_runs_the_teardown_when_the_setup_turned_errexit_on() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Unix process signals" && return
  fi
  printf 'function %s() { set -e; }\nfunction %s() { : >"%s/released"; }\nfunction %s() {\n  : >"%s/started"\n%s\n}\n' \
    set_up_before_script tear_down_after_script "$DIR" test_interrupted "$DIR" \
    '  local i=0; while [ "$i" -lt 100 ]; do sleep 0.05; i=$((i + 1)); done' >"$DIR/a_test.sh"

  _interrupt "$1" --skip-env-file --no-color "$DIR/a_test.sh"

  assert_same 1 "$STATUS"
  assert_file_exists "$DIR/released"
}

function test_a_failing_command_stops_the_hooks_under_watch() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Unix process signals" && return
  fi
  local hook
  for hook in set_up_before_script set_up tear_down tear_down_after_script; do
    printf 'function %s() { cd "%s/missing"; echo %s >>"%s/went_on"; }\n' "$hook" "$DIR" "$hook" "$DIR"
  done >"$DIR/a_test.sh"
  printf 'function %s() { :; }\n' test_watched >>"$DIR/a_test.sh"
  : >"$DIR/went_on"

  ./bashunit --skip-env-file --no-color --watch "$DIR/a_test.sh" >"$DIR/output" 2>&1 &
  local pid=$! ticks=0
  while ! grep -q "Waiting for changes" "$DIR/output" && [ "$ticks" -lt 200 ]; do
    sleep 0.05
    ticks=$((ticks + 1))
  done
  kill -TERM "$pid"
  wait "$pid" 2>/dev/null || true

  assert_contains "Waiting for changes" "$(cat "$DIR/output")"
  assert_empty "$(cat "$DIR/went_on")"
}

# The bootstrap file is loaded once, for all runs of the loop.
function test_each_run_under_watch_has_its_temporary_files() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Unix process signals" && return
  fi
  mkdir "$DIR/tmp"
  echo 'FROM_BOOTSTRAP="$(bashunit::temp_file)"; bashunit::spy a_command' >"$DIR/bootstrap.sh"
  printf 'function %s() { assert_file_exists "$FROM_BOOTSTRAP"; a_command; assert_have_been_called a_command; }\n' \
    test_watched >"$DIR/a_test.sh"
  # On a busy machine, the loop below looks before the run has started.
  : >"$DIR/output"

  TMPDIR="$DIR/tmp" ./bashunit --skip-env-file --no-color --env "$DIR/bootstrap.sh" --watch "$DIR/a_test.sh" \
    >"$DIR/output" 2>&1 &
  local pid=$! run ticks=0
  for run in 1 2; do
    while [ "$(grep -c "Waiting for changes" "$DIR/output")" -lt "$run" ] && [ "$ticks" -lt 1200 ]; do
      sleep 0.05
      ticks=$((ticks + 1))
    done
    touch -t 203001010000 "$DIR/a_test.sh"
  done
  kill -TERM "$pid"
  wait "$pid" 2>/dev/null || true

  assert_same 2 "$(grep -c "1 passed, 1 total" "$DIR/output")"
  assert_empty "$(find "$DIR/tmp" -type f)"
}

function test_stopping_on_a_failure_runs_a_teardown_that_the_setup_defines() {
  printf 'function %s() { eval "%s() { echo released >\\"%s/log\\"; }"; }\nfunction %s() { assert_same 1 2; }\n' \
    set_up_before_script tear_down_after_script "$DIR" test_stops >"$DIR/a_test.sh"

  _run --no-parallel --stop-on-failure "$DIR/a_test.sh"

  assert_same 1 "$STATUS"
  assert_same released "$(cat "$DIR/log" 2>/dev/null)"
}

# A failed assertion skips the ones after it, but only within the same hook.
# @data_provider provide_modes
function test_a_failed_assertion_in_a_file_hook_does_not_hide_the_next_file() {
  local name
  for name in a b; do
    printf 'function %s() { assert_same expected_%s actual; }\nfunction %s() { assert_same 1 1; }\n' \
      set_up_before_script "$name" "test_after_$name" >"$DIR/${name}_test.sh"
  done
  printf 'function %s() { assert_same expected_c actual; }\nfunction %s() { assert_same 1 1; }\n' \
    tear_down_after_script test_before >"$DIR/c_test.sh"

  _run "$1" "$DIR/a_test.sh" "$DIR/b_test.sh" "$DIR/c_test.sh"

  assert_same 1 "$STATUS"
  assert_contains "3 failed" "$OUTPUT"
  assert_contains "expected_b" "$OUTPUT"
  assert_contains "expected_c" "$OUTPUT"
}

# The runner must not keep a copy of stderr open while a hook runs: a server the
# hook starts would inherit it, and a caller reading that pipe would wait.
function test_a_process_left_by_a_file_hook_does_not_hold_the_output_open() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Background processes are slow to start under Git Bash" && return
  fi
  printf 'function %s() { sleep 200 & echo $! >"%s"; }\nfunction %s() { assert_same 1 1; }\n' \
    set_up_before_script "$DIR/pid" test_served >"$DIR/a_test.sh"

  local started=$SECONDS
  _run --no-parallel "$DIR/a_test.sh"

  assert_same 0 "$STATUS"
  # Many seconds, because other tests can keep the machine busy.
  assert_less_than 190 "$((SECONDS - started))"
  kill "$(cat "$DIR/pid")"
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
