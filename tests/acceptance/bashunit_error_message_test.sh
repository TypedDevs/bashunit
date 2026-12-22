#!/usr/bin/env bash
# shellcheck disable=SC2016 # fixture lines are written literally, not expanded
set -euo pipefail

# An error says what went wrong and where: the line that the shell reports, which
# can be in a script that the test calls.

function set_up_before_script() {
  BASHUNIT_BIN="$(pwd)/bashunit"
}

function set_up() {
  DIR="$(bashunit::temp_dir error_message)"
}

# In the folder of the fixtures, so that the paths in the output are short.
# LC_ALL=C, because the messages of Bash are compared.
function _run() {
  STATUS=0
  OUTPUT="$(cd "$DIR" && LC_ALL=C "$BASHUNIT_BIN" --skip-env-file --no-color "$@" 2>&1)" || STATUS=$?
}

# Arguments: $1 - file, then its lines
function _file() {
  local file="$DIR/$1"
  shift
  printf '%s\n' "$@" >"$file"
}

# The error as the console prints it: name, message, place, then more lines.
function _assert_error() {
  local expected="✗ Error: $1"
  shift
  local line
  for line in "$@"; do
    expected="$expected"$'\n'"    $line"
  done
  assert_contains "$expected"$'\n' "$OUTPUT"
}

function provide_modes() {
  bashunit::data_set --no-parallel
  bashunit::data_set --parallel
}

# @data_provider provide_modes
function test_a_shell_error_names_the_failing_line_once() {
  _file a_test.sh 'function test_typo() {' '  local x=1' '  crate_report' '  assert_same 1 1' '}'

  _run "$1" a_test.sh

  assert_same 1 "$STATUS"
  _assert_error "Typo" "crate_report: command not found" "at a_test.sh:3"
  assert_not_contains "Output:" "$OUTPUT"
  assert_not_contains "line 3:" "$OUTPUT"
}

# @data_provider provide_modes
function test_a_shell_error_in_a_sourced_script_names_that_script() {
  _file deploy.sh 'function deploy() {' '  kubectl_nope apply' '}'
  _file a_test.sh 'source ./deploy.sh' 'function test_deploy() {' '  deploy' '  assert_same 1 1' '}'

  _run "$1" a_test.sh

  _assert_error "Deploy" "kubectl_nope: command not found" "at ./deploy.sh:2"
}

function test_the_summary_shows_the_error_with_its_line_of_code() {
  _file a_test.sh 'function test_quoted_typo() {' '  crate_report "a b"' '  assert_same 1 1' '}'

  _run --no-parallel a_test.sh

  local expected='|1) a_test.sh:1
|✗ Error: Quoted typo
|    crate_report: command not found
|    at a_test.sh:2
|    Source:
|    2: crate_report "a b"
|    Rerun:'
  assert_contains "$expected" "$OUTPUT"
}

function test_the_rest_of_the_output_keeps_its_lines() {
  _file a_test.sh 'function test_two() {' '  echo "building"' '  nope_one' '  nope_two' '  assert_same 1 1' '}'

  _run --no-parallel a_test.sh

  _assert_error "Two" "nope_one: command not found" "at a_test.sh:3" "Output:" "  building" \
    "  a_test.sh: line 4: nope_two: command not found"
}

function test_the_output_does_not_repeat_a_failed_assertion() {
  _file a_test.sh 'function test_both() {' '  echo "building"' '  nope_one' '  assert_same 1 2' '}'

  _run --no-parallel a_test.sh

  local expected='✗ Failed: Both
    Expected '\''1'\''
    but got  '\''2'\''
    at a_test.sh:4
✗ Error: Both
    nope_one: command not found
    at a_test.sh:3
    Output:
      building

'
  assert_contains "$expected" "$OUTPUT"
}

function test_the_summary_shows_a_failed_assertion_below_the_error() {
  _file a_test.sh 'function test_error_and_failure() {' '  nope_one' '  assert_same 1 2' '}'

  _run --no-parallel a_test.sh

  local expected='|    Source:
|    2: nope_one
|✗ Failed: Error and failure
|    Expected '\''1'\''
|    but got  '\''2'\''
|    at a_test.sh:3
|    Rerun:'
  assert_contains "$expected" "$OUTPUT"
}

# A line without its end stands in front of the error on the same line.
# @data_provider provide_unfinished_lines
function test_text_in_front_of_the_error_does_not_hide_its_place() {
  _file a_test.sh 'function test_unfinished() {' "  $1" '  nope_after' '  assert_same 1 1' '}'

  _run --no-parallel a_test.sh

  _assert_error "Unfinished" "nope_after: command not found" "at a_test.sh:3" "Output:" "  $2"
}

function provide_unfinished_lines() {
  bashunit::data_set 'printf "Deploying..."' "Deploying..."
  bashunit::data_set 'printf "Step 1: go "' "Step 1: go "
}

# @data_provider provide_unfinished_lines
function test_text_in_front_of_a_failure_does_not_repeat_the_failure() {
  _file a_test.sh 'function test_unfinished_failure() {' "  $1" '  assert_same 1 2' '}'

  _run --no-parallel a_test.sh

  assert_contains $'|    at a_test.sh:3\n|    Output:\n|      '"$2"$'\n|    Source:\n' "$OUTPUT"
}

# These words also mark the results in the output of a test.
function test_a_failure_keeps_a_text_with_the_words_of_a_result() {
  _file a_test.sh 'function test_words() { assert_same "[failed] a [skipped] b [incomplete] c" "x"; }'

  _run --no-parallel a_test.sh

  assert_contains "    Expected '[failed] a [skipped] b [incomplete] c'"$'\n' "$OUTPUT"
  assert_not_contains "Output:" "$OUTPUT"
}

function test_the_progress_of_simple_mode_does_not_hide_the_place() {
  _file a_test.sh 'function test_simple_error() {' '  assert_same 1 2' '  nope_after' '}'

  _run --no-parallel --simple a_test.sh

  assert_contains $'|    nope_after: command not found\n|    at a_test.sh:3\n' "$OUTPUT"
}

function test_a_file_with_the_same_name_elsewhere_is_not_the_place() {
  mkdir "$DIR/sub"
  _file run.sh 'echo "root one"' 'echo "root two"'
  _file sub/run.sh 'echo "sub one"' 'nope_in_sub'
  _file a_test.sh 'function test_other_folder() {' '  (cd sub && bash run.sh)' '  assert_same 1 1' '}'

  _run --no-parallel a_test.sh

  _assert_error "Other folder" "run.sh: line 2: nope_in_sub: command not found" "at a_test.sh:1"
  assert_not_contains "root two" "$OUTPUT"
}

function test_a_real_error_counts_next_to_an_equal_quoted_one() {
  _file lib.sh 'function fails() {' '  nope_same' '}'
  _file a_test.sh 'source ./lib.sh' 'function test_quoted_and_real() {' \
    '  assert_same "first" "$(echo first; fails 2>&1; echo last)"' '  fails' '  :' '}'

  # A diff would change the quoted line.
  BASHUNIT_NO_DIFF=true _run --no-parallel a_test.sh

  assert_contains "✗ Failed: Quoted and real" "$OUTPUT"
  _assert_error "Quoted and real" "nope_same: command not found" "at ./lib.sh:2"
  assert_not_contains "Output:" "$OUTPUT"
}

function test_the_same_wrong_use_twice_shows_once_as_the_error() {
  _file a_test.sh 'function test_wrong_in_a_loop() {' '  for i in 1 2; do assert_same 1; done' '}'

  _run --no-parallel a_test.sh

  _assert_error "Wrong in a loop" "assert_same expects 2 arguments (expected, actual), got 1" "at a_test.sh:2" \
    "Output:" "  bashunit: assertion usage error: assert_same expects 2 arguments (expected, actual), got 1"
}

function test_a_line_that_ends_with_a_colon_is_not_the_error() {
  _file a_test.sh 'function test_prompt() {' "  printf 'Password: '" '  return 5' '}'

  _run --no-parallel a_test.sh

  _assert_error "Prompt" "The last command of the test failed with exit code 5" "at a_test.sh:1" "Output:" \
    "  Password: "
}

function test_a_failed_check_of_an_assertion_shows_its_message_without_internals() {
  _file a_test.sh 'function test_check() { assert_assertion_fails_with "nope" assert_same 1 2; }'

  _run --no-parallel a_test.sh

  assert_contains $'✗ Failed: Check\n    Expected \x27✗ Failed: Check' "$OUTPUT"
  assert_not_contains "[failed]" "$OUTPUT"
}

# @data_provider provide_exits
function test_a_test_that_only_ends_with_a_status_gives_a_reason() {
  _file a_test.sh 'function test_ends() {' '  assert_same 1 1' "  $1" '}'

  _run --no-parallel a_test.sh

  assert_same 1 "$STATUS"
  _assert_error "Ends" "The last command of the test failed with exit code $2" "at a_test.sh:1"
  assert_not_contains "Source:" "$OUTPUT"
}

function provide_exits() {
  bashunit::data_set "return 5" 5
  bashunit::data_set "exit 3" 3
  bashunit::data_set "grep -q nothing /dev/null" 1
}

# @data_provider provide_modes
function test_an_error_in_set_up_names_the_line_of_the_hook() {
  _file a_test.sh 'function set_up() {' '  echo "starting"' '  nope_in_hook' '}' \
    'function test_hooked() { assert_same 1 1; }'

  _run "$1" a_test.sh

  _assert_error "Set up" "nope_in_hook: command not found" "at a_test.sh:3" "Output:" "  starting"
}

function test_an_error_in_a_file_hook_does_not_point_to_another_file() {
  _file a_test.sh 'function test_a() { assert_same 1 1; }'
  _file b_test.sh '' 'function set_up_before_script() {' '  nope_in_hook' '}' 'function test_b() { assert_same 1 1; }'
  _file c_test.sh '' '' 'function set_up_before_script() {' '  return 4' '}' 'function test_c() { assert_same 1 1; }'

  _run --no-parallel a_test.sh b_test.sh c_test.sh

  _assert_error "Set up before script" "nope_in_hook: command not found" "at b_test.sh:3"
  _assert_error "Set up before script" "Hook 'set_up_before_script' failed with exit code 4" "at c_test.sh:3"
  assert_not_contains "Source:"$'\n|    3: function' "$OUTPUT"
  assert_not_contains "at a_test.sh" "$OUTPUT"
}

function test_a_file_that_cannot_be_loaded_says_so() {
  _file a_test.sh '' 'function test_syntax() { if ; }'

  _run --no-parallel a_test.sh

  _assert_error "Cannot load the file" "syntax error near unexpected token \`;'" "at a_test.sh:2"
  assert_contains "|1) a_test.sh:2" "$OUTPUT"
}

function test_an_error_before_a_syntax_error_is_not_the_reason() {
  _file a_test.sh 'source ./optional.sh' '' 'function test_syntax_two() { if ; }'

  _run --no-parallel a_test.sh
  _assert_error "Cannot load the file" "syntax error near unexpected token \`;'" "at a_test.sh:3" "Output:" \
    "  a_test.sh: line 1: ./optional.sh: No such file or directory"

  _run --no-parallel --output json a_test.sh
  assert_contains '"failure_location": { "file": "a_test.sh", "line": 3 }' "$OUTPUT"
  assert_contains "(a_test.sh:3)\na_test.sh: line 1: ./optional.sh" "$OUTPUT"
}

# @data_provider provide_failing_hooks
function test_a_handled_error_is_not_the_reason_of_a_failed_hook() {
  _file a_test.sh "function $1() {" '  read -r _ <missing || true' '  nope_in_hook' '}' \
    'function test_with_failing_hook() { assert_same 1 1; }'

  _run --no-parallel a_test.sh

  _assert_error "$2" "nope_in_hook: command not found" "at a_test.sh:3" "Output:" \
    "  a_test.sh: line 2: missing: No such file or directory"
}

function provide_failing_hooks() {
  bashunit::data_set set_up_before_script "Set up before script"
  bashunit::data_set set_up "Set up"
  bashunit::data_set tear_down "Tear down"
  bashunit::data_set tear_down_after_script "Tear down after script"
}

# The last line can end without a newline, and set_up does not keep tear_down from running.
# @data_provider provide_failing_hooks
function test_the_message_of_a_failed_hook_shows_once() {
  _file a_test.sh "function $1() {" '  echo "Starting"' '  printf "Cannot reach the database"' '  return 1' '}' \
    'function test_with_hook_message() { assert_same 1 1; }'
  if [ "$1" = set_up ]; then
    printf 'function tear_down() { echo "Stopping"; }\n' >>"$DIR/a_test.sh"
  fi

  _run --no-parallel a_test.sh

  assert_contains "✗ Error: $2"$'\n    Starting\n    Cannot reach the database\n    at a_test.sh:1\n' "$OUTPUT"
  # Once in the list and once in the summary.
  assert_same 2 "$(printf '%s\n' "$OUTPUT" | grep -c "Cannot reach the database")"
}

function test_a_file_hook_that_exits_says_so() {
  _file a_test.sh 'function tear_down_after_script() {' '  read -r _ <missing || true' '  exit 3' '}' \
    'function test_with_exit() { assert_same 1 1; }'

  _run --parallel a_test.sh

  _assert_error "Tear down after script" "The hook, or a script it sources, called 'exit'." "at a_test.sh:1" \
    "Output:" "  a_test.sh: line 2: missing: No such file or directory"
}

function test_a_function_called_source_is_not_taken_for_the_load_error() {
  _file a_test.sh 'function test_syntax_one() { if ; }'
  _file b_test.sh 'function worker() { :; }' 'function test_uses_worker() { worker; assert_same 1 1; }'

  _run --no-parallel b_test.sh a_test.sh

  assert_contains "|1) a_test.sh:1" "$OUTPUT"
  assert_not_contains "b_test.sh:" "$OUTPUT"
}

function test_a_timeout_does_not_name_the_line_of_an_earlier_wrong_use() {
  _file a_test.sh 'function test_slow() {' '  assert_same 1' '  sleep 5' '}'

  _run --no-parallel --test-timeout 1 a_test.sh

  _assert_error "Slow" "Test timed out after 1s, last command: 'sleep 5'" "at a_test.sh:3" "Output:"
  assert_contains $'    Output:\n      bashunit: assertion usage error: assert_same' "$OUTPUT"
}

function test_a_wrong_use_in_set_up_names_the_hook() {
  _file a_test.sh 'function set_up() {' '  assert_same 1' '}' 'function test_after_set_up() { assert_same 1 1; }'

  _run --no-parallel a_test.sh

  _assert_error "Set up" "assert_same expects 2 arguments (expected, actual), got 1" "at a_test.sh:1"
  assert_not_contains "Source:" "$OUTPUT"
}

function test_an_error_in_tear_down_does_not_get_the_line_of_a_wrong_use() {
  _file a_test.sh 'function tear_down() {' '  nope_in_teardown' '}' 'function test_wrong_use() {' '  assert_same 1' '}'

  _run --no-parallel a_test.sh

  _assert_error "Tear down" "nope_in_teardown: command not found" "at a_test.sh:2"
}

function test_the_first_of_two_wrong_uses_names_its_own_line() {
  _file a_test.sh 'function test_two_wrong_uses() {' '  assert_same 1' '  true' '  assert_equals' '}'

  _run --no-parallel a_test.sh

  _assert_error "Two wrong uses" "assert_same expects 2 arguments (expected, actual), got 1" "at a_test.sh:2"
}

function test_a_wrong_use_of_an_assertion_names_its_line() {
  _file a_test.sh 'function test_usage() {' '  assert_same 1 1' '  assert_same 1' '}'

  _run --no-parallel a_test.sh

  _assert_error "Usage" "assert_same expects 2 arguments (expected, actual), got 1" "at a_test.sh:3"
}

function test_the_json_report_says_where_the_error_is() {
  _file deploy.sh 'function deploy() { nope_in_script; }'
  _file a_test.sh 'source ./deploy.sh' 'function test_here() {' '  nope_here' '}' 'function test_there() { deploy; }'

  _run --no-parallel --output json a_test.sh

  assert_contains '"failure_location": { "file": "a_test.sh", "line": 3 }' "$OUTPUT"
  assert_contains '"message": "nope_here: command not found (a_test.sh:3)"' "$OUTPUT"
  assert_contains '"message": "nope_in_script: command not found (./deploy.sh:1)"' "$OUTPUT"
}
