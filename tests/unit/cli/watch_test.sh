#!/usr/bin/env bash

# shellcheck disable=SC2329 # Test functions are invoked indirectly by bashunit
############################
# bashunit::watch::is_available
############################

function test_is_available_returns_inotifywait_when_present() {
  bashunit::mock bashunit::watch::_command_exists mock_true

  assert_equals "inotifywait" "$(bashunit::watch::is_available)"
}

function test_is_available_returns_fswatch_when_inotifywait_missing() {
  local call_count=0
  function bashunit::watch::_command_exists() {
    call_count=$((call_count + 1))
    [[ $call_count -eq 2 ]]
  }

  assert_equals "fswatch" "$(bashunit::watch::is_available)"
}

function test_is_available_returns_polling_when_no_tool_found() {
  bashunit::mock bashunit::watch::_command_exists mock_false

  assert_equals "polling" "$(bashunit::watch::is_available)"
}

############################
# bashunit::watch::run — polling fallback (no inotifywait/fswatch)
# run() loops forever, so mock wait_for_change to exit and break the loop.
############################

function test_run_falls_back_to_polling_when_no_tool() {
  bashunit::mock bashunit::watch::is_available echo "polling"
  bashunit::mock bashunit::watch::run_tests true
  function bashunit::watch::wait_for_change() { exit 0; }

  local output
  output=$( (bashunit::watch::run "tests/") 2>&1)

  assert_contains "polling" "$output"
}

function test_run_polling_notice_keeps_install_hints() {
  bashunit::mock bashunit::watch::is_available echo "polling"
  bashunit::mock bashunit::watch::run_tests true
  function bashunit::watch::wait_for_change() { exit 0; }

  local output
  output=$( (bashunit::watch::run "tests/") 2>&1)

  assert_contains "inotify-tools" "$output"
  assert_contains "fswatch" "$output"
}

############################
# bashunit::watch::wait_for_change — tool dispatch
############################

function test_wait_for_change_calls_inotifywait_on_linux() {
  bashunit::spy inotifywait

  bashunit::watch::wait_for_change "inotifywait" "tests/" 2>/dev/null || true

  assert_have_been_called inotifywait
  assert_have_been_called_with_args inotifywait --quiet --recursive --event modify,create,delete,move \
    --include '.*\.sh$' tests/
}

function test_wait_for_change_calls_fswatch_on_macos() {
  bashunit::spy fswatch

  bashunit::watch::wait_for_change "fswatch" "tests/" 2>/dev/null || true

  assert_have_been_called fswatch
  assert_have_been_called_with_args fswatch --recursive --include='.*\.sh$' --exclude='.*' --one-event tests/
}

function test_wait_for_change_does_nothing_for_unknown_tool() {
  bashunit::spy inotifywait
  bashunit::spy fswatch

  bashunit::watch::wait_for_change "unknown-tool" "tests/" 2>/dev/null || true

  assert_not_called inotifywait
  assert_not_called fswatch
}

# bashunit::main::cmd_watch — filter passthrough

function test_cmd_watch_forwards_filter_after_path() {
  bashunit::mock bashunit::watch::run echo

  local output
  output=$(bashunit::main::cmd_watch "tests/" "--filter" "my_test")

  assert_contains "tests/" "$output"
  assert_contains "--filter my_test" "$output"
}

function test_cmd_watch_extracts_path_when_filter_first() {
  bashunit::mock bashunit::watch::run echo

  local output
  output=$(bashunit::main::cmd_watch "--filter" "my_test" "tests/")

  assert_contains "tests/" "$output"
  assert_contains "--filter my_test" "$output"
}

function test_cmd_watch_defaults_path_to_dot() {
  bashunit::mock bashunit::watch::run echo

  local output
  output=$(bashunit::main::cmd_watch "--filter" "my_test")

  assert_contains "." "$output"
  assert_contains "--filter my_test" "$output"
}

# Only `-f/--filter` used to be known as taking a value, so every other
# option's value fell through to the positional branch and became the path
# being watched. `bashunit watch --tag slow tests/` polled a directory named
# `slow`; when the value happened to name a real one it polled that silently.
function test_cmd_watch_does_not_take_an_option_value_as_the_path() {
  bashunit::mock bashunit::watch::run echo

  local output
  output=$(bashunit::main::cmd_watch "--tag" "slow" "tests/")

  assert_same "tests/ --tag slow" "$output"
}

function test_cmd_watch_forwards_every_value_taking_option_with_its_value() {
  bashunit::mock bashunit::watch::run echo

  local output
  output=$(bashunit::main::cmd_watch "--jobs" "4" "--output" "tap" "tests/")

  assert_same "tests/ --jobs 4 --output tap" "$output"
}

# A flag that takes no value must still not swallow the path after it.
function test_cmd_watch_keeps_a_valueless_flag_from_eating_the_path() {
  bashunit::mock bashunit::watch::run echo

  local output
  output=$(bashunit::main::cmd_watch "--parallel" "tests/")

  assert_same "tests/ --parallel" "$output"
}

function test_cmd_watch_defaults_to_the_exact_id_file() {
  bashunit::mock bashunit::watch::run echo
  local output
  output=$(bashunit::main::cmd_watch --id 'my dir/login::special_test.sh::test_login')
  assert_same 'my dir/login::special_test.sh --id my dir/login::special_test.sh::test_login' "$output"
}

function test_cmd_watch_keeps_an_explicit_watch_directory_with_exact_id() {
  bashunit::mock bashunit::watch::run echo
  local output
  output=$(bashunit::main::cmd_watch src/ --id 'tests/login_test.sh::test_login')
  assert_same 'src/ --id tests/login_test.sh::test_login' "$output"
}

function test_watch_runs_the_exact_id_without_the_watch_directory() {
  local fixture output
  fixture=$(bashunit::temp_file)
  printf '%s\n' 'test_id_watch_target() { assert_same ok ok; }' >"$fixture"
  output=$(bashunit::watch::run_tests src/ --no-parallel --id "$fixture::test_id_watch_target")
  assert_contains '1 passed' "$output"
}

function test_watch_keeps_running_after_failed_exact_test_iterations() {
  local fixture output code=0
  fixture=$(bashunit::temp_file)
  printf 'function %s() { assert_same x y; }\n' test_watch_iteration_failure >"$fixture"
  output=$(bash -e -c '
    source "$1/src/cli/watch.sh"
    source "$1/src/main/validate.sh"
    BASHUNIT_ROOT_DIR="$1"
    _BASHUNIT_COLOR_PASSED="" _BASHUNIT_COLOR_DEFAULT="" _BASHUNIT_COLOR_SKIPPED=""
    function bashunit::watch::is_available() { echo fswatch; }
    count=0
    function bashunit::watch::wait_for_change() {
      count=$((count + 1))
      echo "watch iteration $count completed"
      if [ "$count" -eq 2 ]; then exit 0; fi
    }
    bashunit::watch::run "$2" --skip-env-file --no-parallel --id "$2::test_watch_iteration_failure"
  ' _ "$PWD" "$fixture" 2>&1) || code=$?
  assert_same 0 "$code"
  assert_contains 'watch iteration 2 completed' "$output"
}

function test_watch_rejects_an_invalid_exact_id_before_waiting() {
  local output code=0
  output=$(bash -e -c '
    source "$1/src/cli/watch.sh"
    source "$1/src/main/validate.sh"
    BASHUNIT_ROOT_DIR="$1"
    _BASHUNIT_COLOR_PASSED="" _BASHUNIT_COLOR_DEFAULT="" _BASHUNIT_COLOR_SKIPPED=""
    function bashunit::watch::is_available() { echo fswatch; }
    function bashunit::watch::wait_for_change() { echo unexpected_wait; exit 0; }
    bashunit::watch::run . --skip-env-file --id malformed
  ' _ "$PWD" 2>&1) || code=$?
  assert_same 1 "$code"
  assert_contains 'Error: --id' "$output"
  assert_not_contains unexpected_wait "$output"
}

function test_watch_iteration_keeps_nested_command_failure_status() {
  local fixture output
  fixture=$(bashunit::temp_file)
  printf '%s\n' 'test_watch_nested_status() {' \
    '  local code=0' \
    '  local file="$BASHUNIT_ROOT_DIR/tests/acceptance/fixtures/test_bashunit_report_json.sh"' \
    '  "$BASHUNIT_ROOT_DIR/bashunit" --no-parallel --id "$file::test_json_fail_with_quote" >/dev/null || code=$?' \
    '  assert_same 1 "$code"' '}' >"$fixture"
  output=$(bashunit::watch::run_tests "$fixture" --skip-env-file --no-parallel \
    --id "$fixture::test_watch_nested_status")
  assert_contains '1 passed' "$output"
}

function test_watch_polling_detects_an_explicit_file_with_another_extension() {
  local dir sentinel fixture output
  dir=$(bashunit::temp_dir)
  sentinel="$dir/sentinel"
  fixture="$dir/fixture.bash"
  touch -t 200001010000 "$sentinel"
  touch "$fixture"
  output=$(bashunit::watch::_poll_changes "$sentinel" "$fixture")
  assert_same "$fixture" "$output"
  output=$(bashunit::watch::_poll_changes "$sentinel" "$dir")
  assert_empty "$output"
}

function test_watch_polling_looks_behind_a_link_to_a_folder() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Git Bash copies instead of linking" && return
  fi
  local dir
  dir=$(bashunit::temp_dir)
  touch -t 200001010000 "$dir/sentinel"
  mkdir "$dir/real"
  touch "$dir/real/a_test.sh"
  ln -s real "$dir/link"

  assert_same "$dir/link/a_test.sh" "$(bashunit::watch::_poll_changes "$dir/sentinel" "$dir/link")"
}

function test_watch_native_backends_keep_an_explicit_file_with_another_extension() {
  local dir fixture
  dir=$(bashunit::temp_dir)
  fixture="$dir/fixture.bash"
  touch "$fixture"
  bashunit::spy inotifywait
  bashunit::spy fswatch
  bashunit::watch::wait_for_change inotifywait "$fixture"
  bashunit::watch::wait_for_change fswatch "$fixture"
  assert_have_been_called_with_args inotifywait --quiet --recursive --event modify,create,delete,move "$fixture"
  assert_have_been_called_with_args fswatch --recursive --one-event "$fixture"
}

# @data_provider provide_watched_paths
function test_watch_reacts_to_the_files_behind_the_paths_of_the_run() {
  local expected=$1 output
  shift
  function bashunit::watch::run() {
    printf '%s\n' "$*"
    printf '[%s]' "${_BASHUNIT_WATCH_PATHS[@]}"
  }

  output=$(bashunit::main::cmd_watch "$@")

  assert_same "$*"$'\n'"$expected" "$output"
}

function provide_watched_paths() {
  bashunit::data_set "[tests]" tests
  bashunit::data_set "[a_test.sh]" a_test.sh::test_one
  bashunit::data_set "[a_test.sh]" a_test.sh:12
  bashunit::data_set "[a_test.sh][b_test.sh][src]" a_test.sh::test_one b_test.sh:3 src
  bashunit::data_set "[tests/unit/]" "tests/unit/*_test.sh"
  bashunit::data_set "[.]" "*_test.sh"
}

function test_watch_also_reacts_to_the_source_folder() {
  local dir output
  dir=$(bashunit::temp_dir)
  mkdir "$dir/src"
  bashunit::mock bashunit::watch::is_available echo fswatch
  bashunit::mock bashunit::watch::run_tests true
  function bashunit::watch::wait_for_change() {
    printf '[%s]' "$@"
    exit 0
  }

  output=$(cd "$dir" && bashunit::watch::run a_test.sh --simple)

  assert_contains "[fswatch][a_test.sh][src]" "$output"
}

function test_poll_changes_looks_at_every_path() {
  local dir sentinel
  dir=$(bashunit::temp_dir)
  sentinel="$dir/sentinel"
  mkdir "$dir/src"
  touch "$dir/a_test.sh" "$dir/src/app.sh"
  touch -t 200001010000 "$sentinel" "$dir/a_test.sh"

  assert_same "$dir/src/app.sh" "$(bashunit::watch::_poll_changes "$sentinel" "$dir/a_test.sh" "$dir/src")"
}

function test_wait_for_change_passes_every_path_on() {
  bashunit::spy inotifywait
  bashunit::spy fswatch

  bashunit::watch::wait_for_change inotifywait tests src
  bashunit::watch::wait_for_change fswatch tests src

  assert_have_been_called_with_args inotifywait --quiet --recursive --event modify,create,delete,move \
    --include '.*\.sh$' tests src
  assert_have_been_called_with_args fswatch --recursive --include='.*\.sh$' --exclude='.*' --one-event tests src
}

function test_watch_preserves_an_early_test_file_exit_status() {
  local fixture status=0
  fixture=$(bashunit::temp_file)
  printf '%s\n' 'exit 200' >"$fixture"
  bashunit::watch::run_tests "$fixture" --skip-env-file >/dev/null 2>&1 || status=$?
  assert_same 200 "$status"
}
