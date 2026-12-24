#!/usr/bin/env bash
set -euo pipefail

# An assertion can also stand outside of a test: in a hook of the file, in a data provider, at
# the top level of the file or in the bootstrap file. Its failure fails the run, and the output
# says what was expected in each mode, also in those that print no text while the tests run.

function set_up_before_script() {
  BASHUNIT_BIN="$PWD/bashunit"
}

function set_up() {
  DIR="$(bashunit::temp_dir failed_outside)"
}

function _file() {
  printf '%s\n' "$@" >"$DIR/a_test.sh"
}

# In the folder of the fixtures, so that the paths in the output are short.
function _run() {
  STATUS=0
  OUTPUT="$(cd "$DIR" && "$BASHUNIT_BIN" --skip-env-file --no-color "$@" 2>&1)" || STATUS=$?
}

function _count() {
  printf '%s\n' "$OUTPUT" | grep -c -F -- "$1" || true
}

# Arguments: $1 - the place of the assertion
function _file_with_failure_in() {
  case "$1" in
  hook) _file 'function set_up_before_script() {' '  echo "starting"' '  assert_same "ready" "asleep"' '}' ;;
  teardown) _file 'function tear_down_after_script() {' '  (assert_same "ready" "asleep")' '}' ;;
  provider) _file 'function rows() {' '  assert_same "ready" "asleep"' '  echo 1' '}' '# @data_provider rows' ;;
  top) _file 'STATE="asleep"' 'assert_same "ready" "$STATE"' ;;
  esac
  printf '%s\n' 'function test_a() { assert_same 1 1; }' >>"$DIR/a_test.sh"
}

# @data_provider provide_places_and_modes
function test_a_failed_assertion_outside_of_a_test_says_what_it_expected() {
  _file_with_failure_in "$1"
  shift

  _run "$@" a_test.sh

  assert_same 1 "$STATUS"
  assert_contains "but got" "$OUTPUT"
  assert_contains "asleep" "$OUTPUT"
}

function provide_places_and_modes() {
  local place
  for place in hook teardown provider top; do
    bashunit::data_set "$place" --detailed
    bashunit::data_set "$place" --simple
    bashunit::data_set "$place" --simple --parallel
    bashunit::data_set "$place" --no-progress
    bashunit::data_set "$place" --output json
    bashunit::data_set "$place" --output json --parallel
    bashunit::data_set "$place" --output junit
    bashunit::data_set "$place" --output tap
  done
}

function test_the_summary_of_a_simple_run_has_the_text_and_no_progress_character() {
  _file_with_failure_in hook

  _run --simple a_test.sh

  assert_contains "|✗ Error: Set up before script
|    starting
|    ✗ Failed: Assert same
|        Expected 'ready'
|        but got  'asleep'
|        at a_test.sh:3" "$OUTPUT"
  assert_not_contains "|    F" "$OUTPUT"
}

function test_a_failed_assertion_at_the_top_level_is_the_reason_that_the_file_cannot_be_loaded() {
  _file_with_failure_in top

  _run a_test.sh

  assert_contains "✗ Error: Cannot load the file
    An assertion outside its functions failed.
    ✗ Failed: Assert same
        Expected 'ready'
        but got  'asleep'
        at a_test.sh:2" "$OUTPUT"
  # Where it failed, and in the summary.
  assert_same 2 "$(_count "but got")"
}

# A subshell has its own counters, so the run went on and passed.
# @data_provider provide_subshells
function test_a_failure_in_a_subshell_outside_of_a_test_fails_the_run() {
  local mode
  _file "$1" 'function test_a() { assert_same 1 1; }'
  printf '%s\n' "$1" >"$DIR/boot.sh"
  printf '%s\n' 'function test_b() { assert_same 1 1; }' >"$DIR/b_test.sh"

  for mode in --no-parallel --parallel --simple --no-progress "--output json" "--output tap"; do
    # shellcheck disable=SC2086
    _run $mode a_test.sh

    assert_same "top $mode 1" "top $mode $STATUS"
    assert_contains "but got  'asleep'" "$OUTPUT"

    # shellcheck disable=SC2086
    _run $mode --boot boot.sh b_test.sh

    assert_same "bootstrap $mode 1" "bootstrap $mode $STATUS"
    assert_contains "but got  'asleep'" "$OUTPUT"
  done
}

function provide_subshells() {
  bashunit::data_set '(assert_same "ready" "asleep")'
  bashunit::data_set 'echo asleep | while read -r state; do assert_same "ready" "$state"; done'
}

# In a bootstrap file, only Linux knows where the stdout of the main shell goes.
function test_a_bootstrap_file_can_turn_errexit_off_and_on() {
  if bashunit::check_os::is_windows || [ ! -e "/proc/$$/fd/1" ]; then
    bashunit::skip "needs /proc" && return
  fi
  _file 'function test_a() { assert_same 1 1; }'
  printf '%s\n' 'set +e' '(assert_same "ready" "asleep")' >"$DIR/off.sh"
  printf '%s\n' 'TEXT="$(set -e; assert_same "ready" "asleep")"' 'assert_same 1 2 | cat >/dev/null' >"$DIR/on.sh"

  _run --boot off.sh a_test.sh

  assert_same 1 "$STATUS"

  _run --boot on.sh a_test.sh

  assert_same 0 "$STATUS"
}

# Whoever captures the text of a failure wants to look at it.
function test_a_captured_failure_outside_of_a_test_is_none() {
  local mode
  _file 'TEXT="$(set -e; assert_same "ready" "asleep")"' 'assert_same "ready" "asleep" | cat >/dev/null' \
    'function test_a() { assert_contains "asleep" "$TEXT"; }'
  printf '%s\n' 'TEXT="$(assert_same "ready" "asleep")"' >"$DIR/boot.sh"

  for mode in --no-parallel --parallel --simple --no-progress "--output json" "--output tap"; do
    # shellcheck disable=SC2086
    _run $mode --boot boot.sh a_test.sh

    assert_same "$mode 0" "$mode $STATUS"
  done
}

# @data_provider provide_ends
function test_the_text_of_a_failure_is_there_when_the_file_ends_the_run_behind_it() {
  _file 'function test_a() { assert_same 1 1; }'
  printf '%s\n' 'assert_same "ready" "asleep"' "$1" >"$DIR/end_test.sh"

  _run --simple a_test.sh end_test.sh

  assert_same "$2" "$STATUS"
  assert_same 1 "$(_count "but got  'asleep'")"
  assert_contains "the run stopped while loading 'end_test.sh'" "$OUTPUT"

  _run --simple --boot end_test.sh a_test.sh

  assert_same 1 "$STATUS"
  assert_same 1 "$(_count "but got  'asleep'")"
  assert_contains "the bootstrap file did not load: 'end_test.sh'" "$OUTPUT"
}

function provide_ends() {
  bashunit::data_set 'exit 3' 3
  bashunit::data_set 'command -v no_such_tool >/dev/null || exit 0' 1
}

function test_a_skip_beside_a_failure_at_the_top_level_is_shown_once() {
  _file 'bashunit::todo "write it in May"' 'assert_same "ready" "asleep"' 'function test_a() { assert_same 1 1; }'

  _run a_test.sh

  assert_same 1 "$(_count "in May")"
}

# It became a row of the data, and the test ran once more.
# @data_provider provide_quiet_modes
function test_a_todo_in_a_data_provider_is_no_row() {
  _file 'function rows() {' '  bashunit::todo "more rows"' '  echo one' '  echo two' '}' \
    '# @data_provider rows' 'function test_a() { assert_not_empty "$1"; }'

  _run "$@" a_test.sh

  assert_same 0 "$STATUS"
  assert_contains "2 passed" "$OUTPUT"
}

function provide_quiet_modes() {
  bashunit::data_set --detailed
  bashunit::data_set --simple
  bashunit::data_set --no-progress
  bashunit::data_set --parallel
}

function test_a_todo_in_a_data_provider_is_not_counted() {
  _file 'function rows() {' '  bashunit::todo "more rows"' '  echo one' '}' \
    '# @data_provider rows' 'function test_a() { assert_not_empty "$1"; }'

  _run --detailed a_test.sh

  assert_contains "Tests: 1" "$(head -1 <<<"$OUTPUT")"
}

# For example to keep a copy of the output with `exec > >(tee log)`.
function test_a_bootstrap_file_can_move_the_output_of_the_run() {
  _file 'echo "of the file"' 'function test_a() { assert_same 1 1; }'
  printf '%s\n' "exec >'$DIR/log'" 'echo "of the bootstrap file"' >"$DIR/boot.sh"

  _run --boot boot.sh a_test.sh

  assert_same 0 "$STATUS"
  assert_empty "$OUTPUT"
  assert_file_contains "$DIR/log" "of the bootstrap file"
  assert_file_contains "$DIR/log" "of the file"
  assert_file_contains "$DIR/log" "1 passed"
}

function test_a_failure_in_a_subshell_counts_after_a_bootstrap_file_has_moved_the_output() {
  _file 'function test_a() { assert_same 1 1; }'
  printf '%s\n' "exec >'$DIR/log'" '(assert_same "ready" "asleep")' >"$DIR/boot.sh"

  _run --boot boot.sh a_test.sh

  assert_same 1 "$STATUS"
  assert_contains "but got  'asleep'" "$OUTPUT"
}

function test_the_tests_can_use_the_descriptors_that_a_bootstrap_file_opens() {
  _file 'function test_a() { echo "of the test" >&10; echo "of the test" >&12; assert_same 1 1; }'
  printf '%s\n' "exec 10>'$DIR/ten' 12>'$DIR/twelve'" 'echo "of the bootstrap file" >&10' >"$DIR/boot.sh"

  _run --no-parallel --boot boot.sh a_test.sh

  assert_same 0 "$STATUS"
  assert_same $'of the bootstrap file\nof the test' "$(cat "$DIR/ten")"
  assert_same "of the test" "$(cat "$DIR/twelve")"
}

# --boot exports what the file sets. With what bashunit sets, a long text of a failed assertion
# leaves no room for the arguments of a command.
function test_the_commands_of_a_test_do_not_get_the_results_with_a_bootstrap_file() {
  _file 'function test_a() { env >"$OUT"; assert_same 1 1; }'
  printf '%s\n' 'FROM_THE_FILE=yes' 'assert_same 1 1' >"$DIR/boot.sh"

  OUT="$DIR/env" _run --boot boot.sh a_test.sh

  assert_file_contains "$DIR/env" "FROM_THE_FILE=yes"
  assert_file_not_contains "$DIR/env" "_BASHUNIT_TEST_OUTPUT="
  assert_file_not_contains "$DIR/env" "_BASHUNIT_STATE_"
}

# The error stood on stdout, where a reader expects the document.
# @data_provider provide_documents
function test_the_error_of_a_file_that_ends_the_run_is_not_in_the_document() {
  local document
  _file 'echo "why" >&2' 'exit 3' 'function test_a() { assert_same 1 1; }'

  document="$(cd "$DIR" && "$BASHUNIT_BIN" --skip-env-file --output "$1" a_test.sh 2>"$DIR/stderr")" || true

  assert_not_contains "the run stopped" "$document"
  assert_not_contains "why" "$document"
  assert_file_contains "$DIR/stderr" "the run stopped while loading 'a_test.sh'"
  assert_file_contains "$DIR/stderr" "why"
}

function provide_documents() {
  bashunit::data_set json
  bashunit::data_set junit
  bashunit::data_set tap
}

function test_watch_goes_on_after_a_bootstrap_file_that_fails() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Unix process signals" && return
  fi
  mkdir "$DIR/tests"
  printf '%s\n' 'function test_a() { assert_same 1 1; }' >"$DIR/tests/a_test.sh"
  printf '%s\n' 'assert_same "ready" "asleep"' >"$DIR/tests/bootstrap.sh"
  : >"$DIR/output"

  (cd "$DIR" && BASHUNIT_WATCH_INTERVAL=1 exec "$BASHUNIT_BIN" watch tests --skip-env-file --no-color) \
    >"$DIR/output" 2>&1 &
  local pid=$! ticks=0
  while ! grep -q "did not load" "$DIR/output" && [ "$ticks" -lt 600 ]; do
    sleep 0.05
    ticks=$((ticks + 1))
  done
  # The file is repaired, and the next run starts by itself.
  printf '%s\n' 'assert_same "ready" "ready"' >"$DIR/tests/bootstrap.sh"
  touch -t 203001010000 "$DIR/tests/bootstrap.sh"
  while ! grep -q "1 passed" "$DIR/output" && [ "$ticks" -lt 1200 ]; do
    sleep 0.05
    ticks=$((ticks + 1))
  done
  kill -TERM "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true

  assert_contains "1 passed" "$(cat "$DIR/output")"
}

function test_a_file_does_not_repeat_the_failure_of_the_file_before() {
  _file_with_failure_in top
  printf '%s\n' 'assert_same "awake" "drowsy"' 'function test_b() { assert_same 1 1; }' >"$DIR/b_test.sh"

  _run --output json a_test.sh b_test.sh

  assert_same 1 "$(_count "asleep")"
  assert_same 1 "$(_count "drowsy")"
}

# @data_provider provide_bootstrap_modes
function test_a_failed_assertion_in_the_bootstrap_file_fails_the_run() {
  _file 'function test_a() { assert_same 1 1; }'
  printf '%s\n' 'STATE="asleep"' 'assert_same "ready" "$STATE"' >"$DIR/boot.sh"

  _run "$@" --boot boot.sh a_test.sh

  assert_same 1 "$STATUS"
  assert_contains "    but got  'asleep'
    at boot.sh:2" "$OUTPUT"
  assert_contains "the bootstrap file did not load: 'boot.sh'" "$OUTPUT"
  assert_not_contains "passed" "$OUTPUT"
}

function provide_bootstrap_modes() {
  bashunit::data_set --detailed
  bashunit::data_set --simple
  bashunit::data_set --no-progress
  bashunit::data_set --parallel
  bashunit::data_set --output json
}

function test_a_failed_assertion_in_the_default_bootstrap_file_fails_the_run() {
  _file 'function test_a() { assert_same 1 1; }'
  mkdir "$DIR/tests"
  printf '%s\n' 'assert_same "ready" "asleep"' >"$DIR/tests/bootstrap.sh"

  _run a_test.sh

  assert_same 1 "$STATUS"
  assert_contains "the bootstrap file did not load: 'tests/bootstrap.sh'" "$OUTPUT"
}

function test_a_failed_assertion_in_the_bootstrap_file_of_a_benchmark_fails_the_run() {
  printf '%s\n' 'function bench_a() { :; }' >"$DIR/a_bench.sh"
  printf '%s\n' 'assert_same "ready" "asleep"' >"$DIR/boot.sh"

  STATUS=0
  OUTPUT="$(cd "$DIR" && "$BASHUNIT_BIN" bench --skip-env-file --boot boot.sh a_bench.sh 2>&1)" || STATUS=$?

  assert_same 1 "$STATUS"
  assert_contains "the bootstrap file did not load: 'boot.sh'" "$OUTPUT"
}

function test_a_bootstrap_file_can_use_assertions() {
  _file 'function test_a() { assert_same 1 1; }'
  # Two that pass, and one that looks at the text of a failure.
  printf '%s\n' 'assert_same 1 1' '(assert_not_empty "$PWD")' 'TEXT="$(assert_same 1 2)"' >"$DIR/boot.sh"

  _run --boot boot.sh a_test.sh

  assert_same 0 "$STATUS"
  assert_contains "1 passed" "$OUTPUT"
}
