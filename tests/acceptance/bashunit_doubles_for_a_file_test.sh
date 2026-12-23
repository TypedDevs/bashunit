#!/usr/bin/env bash
set -euo pipefail

# A double from set_up_before_script lives in the shell that runs the tests, so the
# code of bashunit must not call it.

# @data_provider provide_doubles
function test_a_double_for_the_whole_file_does_not_change_the_results() {
  local dir mode output status
  dir="$(bashunit::temp_dir)"
  cat >"$dir/doubled_test.sh" <<SH
function set_up_before_script() { $1; }
function tear_down() { echo "from tear_down"; }
function test_passing() { assert_same 1 1; }
function test_failing() { assert_same 1 2; }
function test_failing_too() { assert_same 1 2; }
SH

  for mode in --no-parallel --parallel; do
    status=0
    output="$(./bashunit --skip-env-file --no-color "$mode" "$dir/doubled_test.sh" 2>&1)" || status=$?

    assert_contains "1 passed, 2 failed, 3 total" "$(printf '%s' "$output" | tr -s ' ')"
    assert_same "$mode: 1" "$mode: $status"
  done
}

function provide_doubles() {
  bashunit::data_set "bashunit::mock : 1"
  bashunit::data_set "bashunit::mock cd 1"
  bashunit::data_set "bashunit::mock exit 0"
  bashunit::data_set "bashunit::mock export 1"
  bashunit::data_set "bashunit::mock printf 0"
  bashunit::data_set "bashunit::mock true 1"
  bashunit::data_set "bashunit::mock wait 0"
  bashunit::data_set "bashunit::mock awk echo doubled"
  bashunit::data_set "bashunit::mock date echo Mon"
  bashunit::data_set "bashunit::mock mkdir false"
  bashunit::data_set "bashunit::mock perl echo doubled"
  bashunit::data_set "bashunit::spy exit"
  bashunit::data_set "bashunit::spy wait"
}

# The watchdog of a timeout has its files and its clock in the shell of the file.
# @data_provider provide_doubles_that_a_timeout_could_meet
function test_a_double_for_the_whole_file_does_not_disturb_a_timeout() {
  _write a_test.sh "function set_up_before_script() { bashunit::mock $1; }
function test_quick() { assert_same 1 1; }
function test_quick_failure() { assert_same 1 2; }"

  _run_dir "$2" --test-timeout 20

  assert_contains "1 passed, 1 failed, 2 total" "$RUN_OUTPUT"
  assert_not_contains "timed out" "$RUN_OUTPUT"
}

function provide_doubles_that_a_timeout_could_meet() {
  local double
  for double in "cat echo doubled" "kill 0" "rm 0" "sleep 0"; do
    bashunit::data_set "$double" --no-parallel
    bashunit::data_set "$double" --parallel
  done
}

function test_doubles_do_not_change_how_a_failure_looks() {
  local names="awk cat cut date env git grep head rm sed tail tr" plain
  _write a_test.sh "function set_up() {
  for name in \$DOUBLES; do bashunit::mock \$name echo doubled; done
}
function test_with_a_difference() { assert_same \$'one\\ntwo\\nthree' \$'one\\n2\\nthree'; }
function test_with_output() { echo 'some output'; assert_contains x abc; }
function test_with_an_error() { no_such_command_here; }"

  DOUBLES="" _run_dir --no-parallel
  plain=$RUN_OUTPUT
  DOUBLES=$names _run_dir --no-parallel

  assert_same "$(_without_times "$plain")" "$(_without_times "$RUN_OUTPUT")"
}

function _without_times() {
  sed -e 's/[0-9.]*m\{0,1\}s$/TIME/' -e 's/  *TIME$/ TIME/' <<<"$1"
}

function test_a_double_of_date_does_not_change_the_reports() {
  local dir
  dir="$(bashunit::temp_dir)"
  printf 'function set_up_before_script() { bashunit::mock date echo Mon; }\nfunction test_one() { sleep 0.01; }\n' \
    >"$dir/date_test.sh"

  ./bashunit --skip-env-file --log-junit "$dir/out.xml" --report-json "$dir/out.json" "$dir/date_test.sh" \
    >/dev/null 2>&1

  assert_matches 'timestamp="[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}"' "$(cat "$dir/out.xml")"
  assert_matches '"duration_ms": [1-9]' "$(cat "$dir/out.json")"
}

function test_the_code_under_test_still_gets_the_double() {
  bashunit::mock cd echo "went to"
  bashunit::spy wait

  assert_same "went to /no/such/folder" "$(cd /no/such/folder)"
  wait %1
  assert_have_been_called_with wait "%1"
}

function test_an_exit_trap_of_the_test_gets_the_double() {
  local dir
  dir="$(bashunit::temp_dir)"
  cat >"$dir/trap_test.sh" <<'SH'
function to_log() { echo "double got $1" >"$TRAP_LOG"; }
function test_trap() {
  bashunit::mock cd to_log
  trap 'cd /no/such/folder' EXIT
  assert_same 1 1
}
SH

  TRAP_LOG="$dir/log" ./bashunit --skip-env-file "$dir/trap_test.sh" >/dev/null 2>&1

  assert_same "double got /no/such/folder" "$(cat "$dir/log")"
}

# These assertions print their arguments into another program.
function test_a_double_of_printf_does_not_hide_a_failed_assertion() {
  local dir output
  dir="$(bashunit::temp_dir)"
  cat >"$dir/printf_test.sh" <<'SH'
function set_up() { bashunit::mock printf 0; }
function test_ignore_case() { assert_contains_ignore_case "zzz" "abc"; }
function test_format() { assert_string_not_matches_format "%d" "123"; }
function test_line_count() { assert_line_count 1 $'one\ntwo'; }
SH

  output="$(./bashunit --skip-env-file --no-color "$dir/printf_test.sh" 2>&1)" || true

  assert_contains "3 failed, 3 total" "$(printf '%s' "$output" | tr -s ' ')"
}

# Writes a file into DIR. Arguments: $1 - its name, $2 - its text
function _write() {
  printf '%s\n' "$2" >"$DIR/$1"
}

# Runs the tests in DIR. Arguments: $1 - the mode, more options behind it
function _run_dir() {
  RUN_STATUS=0
  RUN_OUTPUT=$(./bashunit --skip-env-file --no-color "$@" "$DIR" 2>&1) || RUN_STATUS=$?
}

function set_up() {
  DIR="$(bashunit::temp_dir)"
}

# @data_provider provide_run_modes
function test_the_doubles_of_a_file_end_with_the_file() {
  _write bootstrap.sh 'function greet() { echo "hello"; }'
  _write a_test.sh 'bashunit::mock id echo "id of a"
function set_up_before_script() {
  bashunit::mock whoami <<<"whoami of a"
  bashunit::mock greet echo "greet of a"
  bashunit::mock_sequence uname one two
  bashunit::spy basename
}
function test_a_has_its_doubles() { assert_same "id of a whoami of a greet of a" "$(id) $(whoami) $(greet)"; }'
  _write b_test.sh 'function set_up_before_script() { greet >"$LOG"; }
function test_b_commands() {
  assert_not_contains " of a" "$(id; whoami)"
  assert_not_empty "$(uname)" "$(basename a/b)"
}
function test_b_function() { assert_same "hello hello" "$(greet) $(cat "$LOG")"; }
function test_b_has_no_spy() { assert_fails_with_no_spy; }
function assert_fails_with_no_spy() {
  assert_contains "create it first" "$(assert_have_been_called basename)"
}'

  LOG="$DIR/log" _run_dir "$1" --env "$DIR/bootstrap.sh"

  assert_contains "4 passed, 4 total" "$RUN_OUTPUT"
  assert_same 0 "$RUN_STATUS"
}

function provide_run_modes() {
  bashunit::data_set --no-parallel
  bashunit::data_set --parallel
}

# @data_provider provide_files_that_end_early
function test_the_doubles_of_a_file_that_ends_early_end_too() {
  _write a_test.sh "bashunit::mock whoami echo 'whoami of a'
$1"
  _write b_test.sh 'function test_b() { assert_not_same "whoami of a" "$(whoami)"; }'

  _run_dir "$2" --filter test_b

  assert_contains "Passed: B" "$RUN_OUTPUT"
}

function provide_files_that_end_early() {
  local mode
  for mode in --no-parallel --parallel; do
    bashunit::data_set 'function test_left_out_by_the_filter() { assert_same 1 1; }' "$mode"
    bashunit::data_set 'function set_up_before_script() { return 1; }
function test_b_behind_a_failure() { assert_same 1 1; }' "$mode"
    bashunit::data_set 'function set_up_before_script() { bashunit::skip; }
function test_b_behind_a_skip() { assert_same 1 1; }' "$mode"
  done
}

# @data_provider provide_run_modes
function test_the_doubles_of_a_bootstrap_file_are_the_same_in_each_file() {
  _write bootstrap.sh 'bashunit::mock whoami <<<"nobody \$HOME"
bashunit::mock id echo "no id"
bashunit::spy basename "echo no name"'
  _write a_test.sh 'function set_up_before_script() {
  bashunit::mock whoami echo "whoami of a"
  bashunit::unmock id
  bashunit::spy basename "echo name of a"
}
function test_a_replaces_doubles() {
  assert_same "whoami of a, name of a" "$(whoami), $(basename)"
  assert_not_same "no id" "$(id)"
}'
  _write b_test.sh 'function test_b() {
  assert_same "nobody \$HOME, no id, no name" "$(whoami), $(id), $(basename)"
  assert_have_been_called basename
}
function test_b_can_remove_them() {
  bashunit::unmock whoami
  assert_not_contains nobody "$(whoami)"
}'

  _run_dir "$1" --env "$DIR/bootstrap.sh"

  assert_contains "3 passed, 3 total" "$RUN_OUTPUT"
}

# @data_provider provide_run_modes
function test_a_spy_of_a_bootstrap_file_is_back_after_a_file_removed_it() {
  _write bootstrap.sh 'bashunit::spy basename "echo no name"
bashunit::mock_sequence uname "echo one" "echo two"'
  _write a_test.sh 'function set_up_before_script() { bashunit::unmock basename; bashunit::unmock uname; }
function test_a_has_the_commands() { assert_not_contains "no name" "$(basename a/b)$(uname)"; }'
  _write b_test.sh 'function test_b_has_the_spy() {
  assert_same "no name x" "$(basename x 2>&1)"
  assert_have_been_called_with basename x
  assert_same "one two" "$(uname) $(uname)"
}'

  _run_dir "$1" --env "$DIR/bootstrap.sh"

  assert_contains "2 passed, 2 total" "$RUN_OUTPUT"
}

function test_a_double_of_a_hook_does_not_bring_the_hook_into_the_next_file() {
  _write a_test.sh 'function tear_down() { echo x >>"$LOG"; }
bashunit::spy tear_down
function test_a_with_a_spy() { assert_same 1 1; }'
  _write b_test.sh 'function test_b_without_a_hook() { assert_same 1 1; }'

  LOG="$DIR/log" _run_dir --no-parallel

  assert_contains "2 passed, 2 total" "$RUN_OUTPUT"
  assert_file_not_exists "$DIR/log"
}

function test_a_double_of_unset_does_not_keep_the_others() {
  _write a_test.sh 'function set_up_before_script() {
  bashunit::mock whoami echo "whoami of a"
  bashunit::mock unset true
}
function test_a_with_unset() { assert_same "whoami of a" "$(whoami)"; }'
  _write b_test.sh 'function test_b_after_unset() { assert_not_same "whoami of a" "$(whoami)"; }'

  _run_dir --no-parallel

  assert_contains "2 passed, 2 total" "$RUN_OUTPUT"
}

function test_a_bootstrap_file_can_remove_its_own_double() {
  _write bootstrap.sh 'bashunit::mock whoami echo x; unset -f whoami'
  _write a_test.sh 'function test_a_without_double() { assert_not_same x "$(whoami)"; }'

  _run_dir --no-parallel --env "$DIR/bootstrap.sh"

  assert_contains "1 passed, 1 total" "$RUN_OUTPUT"
  assert_not_contains "not a function" "$RUN_OUTPUT"
}

# The main shell is at the next file while these tests still run.
function test_tests_of_a_parallel_run_keep_the_calls_of_a_spy_for_the_file() {
  _write a_test.sh 'function set_up_before_script() { bashunit::spy ping; ping before; }
function test_slow() {
  sleep 0.5
  assert_have_been_called_with ping before
}'
  _write b_test.sh 'function test_b() { assert_same 1 1; }'

  _run_dir --parallel

  assert_contains "2 passed, 2 total" "$RUN_OUTPUT"
}

# @data_provider provide_run_modes
function test_the_sandbox_blocks_a_command_again_when_its_double_ends() {
  _write a_test.sh 'function set_up_before_script() { bashunit::mock whoami echo "whoami of a"; }
function test_a_in_the_sandbox() { assert_same "whoami of a" "$(whoami)"; }'
  _write b_test.sh 'function test_b() { assert_not_empty "$(whoami)"; }'

  _run_dir "$1" --sandbox

  assert_contains "'whoami' is not mocked and not allowed" "$RUN_OUTPUT"
  assert_contains "1 passed, 1 failed, 2 total" "$RUN_OUTPUT"
}

function test_the_doubles_of_a_benchmark_file_end_with_the_file() {
  _write a_bench.sh 'function set_up_before_script() { bashunit::mock whoami echo "whoami of a"; }
function bench_a() { whoami; }'
  _write b_bench.sh 'function bench_b() { whoami >"$LOG"; }'

  LOG="$DIR/log" ./bashunit bench "$DIR" >/dev/null 2>&1

  assert_file_exists "$DIR/log"
  assert_file_not_contains "$DIR/log" "whoami of a"
}

# For example a Mac with the date of GNU, or a newer jq.
# @data_provider provide_files_that_set_path
function test_a_path_for_the_whole_run_is_also_for_the_assertions() {
  mkdir "$DIR/bin"
  printf '#!/bin/sh\necho 1704153600\n' >"$DIR/bin/date"
  chmod +x "$DIR/bin/date"
  _write "$1" "PATH=\"$DIR/bin:\$PATH\""
  _write a_test.sh 'function test_a() { assert_date_equals "the special day" 1704153600; }'
  local bin=$PWD/bashunit output

  output="$(cd "$DIR" && HOME=$DIR "$bin" --no-color "$2" a_test.sh 2>&1)" || true

  assert_contains "1 passed, 1 total" "$output"
}

function provide_files_that_set_path() {
  bashunit::data_set bootstrap.sh --boot=bootstrap.sh
  bashunit::data_set .env --no-parallel
  bashunit::data_set .bash_profile --login
}
