#!/usr/bin/env bash
set -euo pipefail

# What goes wrong outside of the tests, while a file loads or a data provider runs. The
# tests assert no words of Bash, because they can be in another language.

function set_up_before_script() {
  BASHUNIT_BIN="$PWD/bashunit"
}

function set_up() {
  DIR="$(bashunit::temp_dir)"
}

function _file() {
  printf '%s\n' "$@" >"$DIR/a_test.sh"
}

function _run() {
  STATUS=0
  OUTPUT="$(cd "$DIR" && "$BASHUNIT_BIN" --skip-env-file --no-color "$@" 2>&1)" || STATUS=$?
}

function _count() {
  printf '%s\n' "$OUTPUT" | grep -c -F -- "$1" || true
}

# @data_provider provide_broken_files
function test_an_error_of_the_shell_while_a_file_loads_fails_the_run() {
  _file "$2" 'function test_after_error() { assert_same 1 1; }'

  _run "$1" a_test.sh

  assert_same 1 "$STATUS"
  assert_contains $'✗ Error: Cannot load the file\n    '"$3" "$OUTPUT"
  assert_contains $'\n    at a_test.sh:1\n' "$OUTPUT"
  assert_not_contains "Passed: After error" "$OUTPUT"
}

function provide_broken_files() {
  local mode
  for mode in --no-parallel --parallel; do
    bashunit::data_set "$mode" 'source ./no_such_lib.sh' ./no_such_lib.sh:
    bashunit::data_set "$mode" 'VALUE=$(no_such_command)' no_such_command:
  done
  bashunit::data_set --no-parallel '[ "$NO_NUMBER" -gt 3 ]' "[: "
  bashunit::data_set --no-parallel 'cd ./no_such_folder' "cd: ./no_such_folder: "
  bashunit::data_set --no-parallel 'read -r VALUE <./no_such_file' "./no_such_file: "
}

# @data_provider provide_handled_errors
function test_an_error_that_the_file_handles_while_it_loads_is_only_shown() {
  _file "$1" 'function test_after_handled() { assert_same 1 1; }'

  _run a_test.sh

  assert_same 0 "$STATUS"
  assert_contains "Passed: After handled" "$OUTPUT"
  assert_same 1 "$(_count "no_such_")"
}

function provide_handled_errors() {
  bashunit::data_set 'CORES=$(no_such_nproc || echo 2)'
  bashunit::data_set 'cd ./no_such_folder || true'
  bashunit::data_set 'source ./no_such_lib.sh || true'
  bashunit::data_set 'read -r VALUE <./no_such_file || VALUE=1'
  bashunit::data_set 'if no_such_command; then :; fi'
  # The command behind it fails, but not because of that error.
  bashunit::data_set $'CORES=$(no_such_nproc || echo 2)\nread -r -d "" TEXT <<<text\n:'
  bashunit::data_set $'CORES=$(no_such_nproc || echo 2)\nVERSION=$(exit 128)\n:'
}

function test_a_failing_command_is_not_blamed_for_the_same_line_of_another_file() {
  printf '%s\n' '' 'cd ./no_such_folder || true' >"$DIR/lib.sh"
  _file 'source ./lib.sh' 'false' 'function test_same_line() { assert_same 1 1; }'

  _run a_test.sh

  assert_same 0 "$STATUS"
  assert_contains "Passed: Same line" "$OUTPUT"
}

function test_an_error_in_a_file_that_the_file_loads_has_its_own_place() {
  printf '%s\n' '' 'no_such_command_in_lib' ':' >"$DIR/lib.sh"
  _file 'source ./lib.sh' 'function test_with_lib() { assert_same 1 1; }'

  _run a_test.sh

  assert_same 1 "$STATUS"
  assert_contains $'✗ Error: Cannot load the file\n    no_such_command_in_lib:' "$OUTPUT"
  assert_contains $'\n    at ./lib.sh:2\n' "$OUTPUT"
}

function test_a_syntax_error_in_a_file_that_the_file_loads_fails_the_run() {
  printf '%s\n' 'if' ';' >"$DIR/lib.sh"
  _file 'source ./lib.sh || true' 'function test_with_broken_lib() { assert_same 1 1; }'

  _run a_test.sh

  assert_same 1 "$STATUS"
  assert_contains $'✗ Error: Cannot load the file\n' "$OUTPUT"
  assert_contains $'\n    at ./lib.sh:2\n' "$OUTPUT"
}

function test_a_function_that_misses_a_command_while_a_file_loads_fails_the_run() {
  _file 'function prepare() { no_such_command; }' 'prepare' 'function test_after_function() { assert_same 1 1; }'

  _run a_test.sh

  assert_same 1 "$STATUS"
  assert_contains $'✗ Error: Cannot load the file\n    no_such_command:' "$OUTPUT"
}

# bashunit loads all files into one shell, where the second declaration is refused.
# @data_provider provide_modes
function test_two_files_can_load_the_same_constants() {
  printf '%s\n' 'readonly LIB_ONE=1' 'declare -r LIB_TWO=2' >"$DIR/lib.sh"
  _file 'source ./lib.sh' 'function test_constant_one() { assert_same 1 "$LIB_ONE"; }'
  printf '%s\n' 'source ./lib.sh' 'function test_constant_two() { assert_same 2 "$LIB_TWO"; }' >"$DIR/b_test.sh"

  _run "$1" a_test.sh b_test.sh

  assert_same 0 "$STATUS"
  assert_contains "Tests:      2 passed, 2 total" "$OUTPUT"
  assert_not_contains "LIB_ONE" "$OUTPUT"
  assert_not_contains "LIB_TWO" "$OUTPUT"
}

# The value is the one of the first file then, so it is worth a message.
function test_a_constant_that_the_file_itself_cannot_set_is_shown() {
  _file 'readonly LIMIT=1' 'function test_limit_one() { assert_same 1 "$LIMIT"; }'
  printf '%s\n' 'readonly LIMIT=2' 'function test_limit_two() { assert_same 2 "$LIMIT"; }' >"$DIR/b_test.sh"

  _run a_test.sh b_test.sh

  assert_same 1 "$STATUS"
  assert_same 1 "$(printf '%s\n' "$OUTPUT" | grep -c "^b_test.sh: .*LIMIT")"
  assert_contains "Failed: Limit two" "$OUTPUT"
}

function test_a_data_provider_can_load_the_same_constants_as_the_file() {
  printf '%s\n' 'readonly LIB_ROWS=1' >"$DIR/lib.sh"
  _file 'source ./lib.sh' 'function rows() { source ./lib.sh; bashunit::data_set "$LIB_ROWS"; }' \
    '# @data_provider rows' 'function test_with_constant() { assert_same 1 "$1"; }'

  _run a_test.sh

  assert_same 0 "$STATUS"
  assert_not_contains "LIB_ROWS" "$OUTPUT"
}

# The runner has an ERR trap while a file loads, which `set -E` would extend to the tests.
function test_a_test_does_not_get_the_err_trap_of_the_runner() {
  _file 'set -E' 'function test_err_trap() { assert_empty "$(trap -p ERR)"; }'

  _run a_test.sh

  assert_same 0 "$STATUS"
  assert_contains "Passed: Err trap" "$OUTPUT"
}

function test_the_first_error_is_the_reason() {
  _file 'source ./no_such_lib.sh' 'set_up_lib' 'function test_after_two() { assert_same 1 1; }'

  _run a_test.sh

  assert_contains $'✗ Error: Cannot load the file\n    ./no_such_lib.sh:' "$OUTPUT"
  assert_contains $'    Output:\n      a_test.sh: ' "$OUTPUT"
  assert_contains "set_up_lib" "$OUTPUT"
}

function test_a_list_reports_an_error_while_a_file_loads() {
  _file 'source ./no_such_lib.sh' 'function test_in_list() { assert_same 1 1; }'

  _run --list a_test.sh

  assert_same 1 "$STATUS"
  assert_contains "cannot load 'a_test.sh'" "$OUTPUT"
}

# @data_provider provide_files_with_a_note
function test_a_note_on_stderr_while_a_file_loads_is_shown_once() {
  _file 'echo "note from the file" >&2' "$@" 'function test_with_note() { assert_same 1 1; }'

  _run a_test.sh

  assert_same 0 "$STATUS"
  assert_same 1 "$(_count "note from the file")"
}

# The second one is counted by loading it, which runs its code once more.
function provide_files_with_a_note() {
  bashunit::data_set 'VALUE=1'
  bashunit::data_set 'function rows() { bashunit::data_set 1; }' '# @data_provider rows' \
    'function test_with_rows() { assert_same 1 "$1"; }'
}

# @data_provider provide_modes
function test_an_error_of_the_shell_in_a_data_provider_fails_the_test() {
  _file 'function rows() { bashunit::data_set 1; no_such_command; }' '# @data_provider rows' \
    'function test_with_rows() { assert_same 1 "$1"; }' 'function test_without_rows() { assert_same 1 1; }'

  _run "$1" a_test.sh

  assert_same 1 "$STATUS"
  assert_contains $'✗ Error: With rows\n    data provider \'rows\' failed: no_such_command:' "$OUTPUT"
  assert_contains $'\n    at a_test.sh:1\n' "$OUTPUT"
  assert_contains "Passed: Without rows" "$OUTPUT"
  assert_contains "Tests:      1 passed, 1 failed, 2 total" "$OUTPUT"
}

function test_the_error_of_a_data_provider_is_complete() {
  _file 'function rows() {' '  echo "first note" >&2' '  no_such_one' '  no_such_two' '}' '# @data_provider rows' \
    'function test_with_errors() { assert_same 1 "$1"; }'

  _run a_test.sh

  assert_contains $'    data provider \'rows\' failed: no_such_one:' "$OUTPUT"
  assert_contains $'    at a_test.sh:3\n    Output:\n      first note\n      a_test.sh: ' "$OUTPUT"
  assert_contains "no_such_two:" "$OUTPUT"

  _run --output json a_test.sh

  assert_contains '"failure_location": { "file": "a_test.sh", "line": 3 }' "$OUTPUT"
}

# Its message became data, and the test could pass with it.
# @data_provider provide_assertions_that_fail
function test_a_failed_assertion_in_a_data_provider_fails_the_test() {
  _file 'function rows() {' '  bashunit::data_set "a row"' "  $2" '}' '# @data_provider rows' \
    'function test_with_rows() { assert_not_empty "$1"; }' 'function test_without_rows() { assert_same 1 1; }'

  _run "$1" a_test.sh

  assert_same 1 "$STATUS"
  assert_contains "✗ Error: With rows
    data provider 'rows' failed: an assertion in it failed
    at a_test.sh:3" "$OUTPUT"
  assert_contains "      ✗ Failed: Assert same
          Expected 'ready'
          but got  'asleep'
          at a_test.sh:3" "$OUTPUT"
  assert_contains "Tests:      1 passed, 1 failed, 2 total" "$OUTPUT"
}

function provide_assertions_that_fail() {
  bashunit::data_set --no-parallel 'assert_same "ready" "asleep"'
  bashunit::data_set --parallel 'assert_same "ready" "asleep"; return 0'
  bashunit::data_set --no-parallel 'echo "asleep" | while read -r state; do assert_same "ready" "$state"; done'
  bashunit::data_set --parallel '(assert_same "ready" "asleep")'
}

function test_a_failed_assertion_that_ends_the_data_provider_fails_the_test() {
  _file 'function one_row() { bashunit::data_set "of the test before"; }' '# @data_provider one_row' \
    'function test_before() { assert_not_empty "$1"; }' \
    'function rows() {' '  bashunit::data_set 1' '  assert_same 1 2' '  exit 0' '}' '# @data_provider rows' \
    'function test_with_rows() { assert_same 1 "$1"; }'

  _run a_test.sh

  assert_same 1 "$STATUS"
  assert_contains $'failed: an assertion in it failed\n    at a_test.sh:6\n' "$OUTPUT"
  assert_contains $'✗ Failed: Assert same\n' "$OUTPUT"
}

function test_a_data_provider_can_use_assertions() {
  _file 'function rows() {' '  assert_same 1 1' '  bashunit::data_set "$(assert_same "x" "y")"' \
    '  assert_same 1 2 >/dev/null || true' '}' \
    '# @data_provider rows' 'function test_with_rows() { assert_contains "✗ Failed" "$1"; }'

  _run a_test.sh

  assert_same 0 "$STATUS"
  assert_contains "Tests:      1 passed, 1 total" "$OUTPUT"
  assert_contains "Assertions: 1 passed, 1 total" "$OUTPUT"
}

# @data_provider provide_modes
function test_a_skip_in_a_data_provider_skips_the_test() {
  _file 'function rows() { bashunit::data_set 1; bashunit::skip_if true "no docker"; bashunit::data_set 2; }' \
    '# @data_provider rows' 'function test_with_rows() { assert_not_empty "$1"; }' \
    'function other_rows() { bashunit::skip "no $NAME"; }' \
    '# @data_provider other_rows' 'function test_with_other_rows() { assert_not_empty "$1"; }' \
    'function test_without_rows() { assert_same 1 1; }'

  NAME="Tom & \"Jerry\"" _run "$1" --detailed a_test.sh

  assert_same 0 "$STATUS"
  assert_contains $'Skipped: With rows    no docker\n' "$OUTPUT"
  assert_contains $'Skipped: With other rows    no Tom & "Jerry"\n' "$OUTPUT"
  assert_contains "Tests:      1 passed, 2 skipped, 3 total" "$OUTPUT"
}

function test_a_data_provider_that_starts_a_server_does_not_block_the_run() {
  local start=$SECONDS
  _file 'function rows() { sleep 30 & echo $! >>pids; bashunit::data_set 1; }' '# @data_provider rows' \
    'function test_with_rows() { assert_same 1 "$1"; }'

  _run a_test.sh

  # shellcheck disable=SC2046
  kill $(cat "$DIR/pids")
  assert_same 0 "$STATUS"
  assert_less_than 25 "$((SECONDS - start))"
}

function provide_modes() {
  bashunit::data_set --no-parallel
  bashunit::data_set --parallel
}

function test_a_note_of_a_data_provider_is_shown_once() {
  _file 'function rows() { echo "note from the provider" >&2; bashunit::data_set 1; }' '# @data_provider rows' \
    'function test_with_rows() { assert_same 1 "$1"; }'

  _run a_test.sh

  assert_same 0 "$STATUS"
  assert_same 1 "$(_count "note from the provider")"
}

function test_an_error_of_the_shell_while_a_benchmark_loads_fails_it() {
  printf '%s\n' 'source ./no_such_lib.sh' 'function bench_after_error() { :; }' >"$DIR/a_bench.sh"

  _run_bench

  assert_same 1 "$STATUS"
  assert_contains "no_such_lib.sh" "$OUTPUT"
}

function _run_bench() {
  STATUS=0
  OUTPUT="$(cd "$DIR" && "$BASHUNIT_BIN" bench --skip-env-file --no-color a_bench.sh 2>&1)" || STATUS=$?
}
