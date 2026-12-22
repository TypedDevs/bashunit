#!/usr/bin/env bash
set -euo pipefail

# The classifier scans a failing test's captured output for shell-error phrases.
# That output also carries bashunit's own rendering, so a failure message -- or
# a test that legitimately quotes a diagnostic -- used to be misread as a
# runtime error and reported twice, as Failed and as Error, for one cause.
function test_quoting_a_diagnostic_is_not_a_runtime_error() {
  local fixture=tests/acceptance/fixtures/runtime_error/quotes_a_diagnostic.sh
  local output exit_code=0

  output=$(NO_COLOR=1 ./bashunit --no-parallel --skip-env-file "$fixture" 2>&1) || exit_code=$?

  assert_same 1 "$exit_code"
  assert_contains "✗ Failed: Quotes a shell diagnostic as data" "$output"
  assert_not_contains "✗ Error: Quotes a shell diagnostic as data" "$output"
}

# The regression guard: a test that really does hit a shell error must still be
# classified as one.
#
# Pinned to LC_ALL=C, because it quotes the English message of Bash.
function test_a_real_shell_error_is_still_reported() {
  local fixture=tests/acceptance/fixtures/runtime_error/real_error.sh
  local output exit_code=0

  output=$(LC_ALL=C NO_COLOR=1 ./bashunit --no-parallel --skip-env-file "$fixture" 2>&1) || exit_code=$?

  assert_same 1 "$exit_code"
  assert_contains "✗ Error: Hits a real shell error" "$output"
  assert_contains "command not found" "$output"
}

# A test can fail an assertion *and* hit a shell error. The reported error must
# be the diagnostic alone: extracting it from the whole capture stripped to the
# first ": " anywhere, which landed inside bashunit's own "✗ Failed: <name>"
# rendering, so the error read as the failure text with the diagnostic glued on
# ("...but got 'b' at file:2file: line 8: nope: command not found").
function test_an_assertion_failure_does_not_leak_into_the_error_message() {
  local fixture=tests/acceptance/fixtures/runtime_error/fails_and_errors.sh
  local output exit_code=0

  output=$(LC_ALL=C NO_COLOR=1 ./bashunit --no-parallel --skip-env-file "$fixture" 2>&1) || exit_code=$?

  assert_same 1 "$exit_code"
  assert_contains $'    no_such_command_from_a_fixture: command not found\n    at '"$fixture:8" "$output"
  # The failure text must not appear inside the error message line.
  assert_not_contains "but got  'b'    at" "$output"
}

# A test of a script compares what it printed, which can be an error of the shell.
# @data_provider provide_quoted_errors
function test_an_error_that_a_failed_assertion_quotes_is_not_an_error_of_the_test() {
  local dir output status=0
  dir="$(bashunit::temp_dir)"
  printf '%s\n' 'echo "Deploying"' 'no_such_command' >"$dir/deploy.sh"
  printf '%s\n' 'function test_quoting() {' "  local output; output=\"\$(bash '$dir/deploy.sh' 2>&1)\"" \
    "  $1" '}' >"$dir/quote_test.sh"

  output="$(./bashunit --skip-env-file --no-color "$dir/quote_test.sh" 2>&1)" || status=$?

  assert_same 1 "$status"
  assert_contains "✗ Failed: Quoting" "$output"
  assert_not_contains "✗ Error" "$output"
}

function provide_quoted_errors() {
  bashunit::data_set 'assert_contains "Deployed" "$output"'
  bashunit::data_set 'assert_same "Deployed" "$output"'
  bashunit::data_set 'assert_empty "${output#*$'"'\\n'"'}"'
}

# @data_provider provide_unfinished_output
function test_a_wrong_use_of_an_assertion_after_unfinished_output_fails_the_test() {
  local dir output mode status
  dir="$(bashunit::temp_dir)"
  printf '%s\n' 'function test_wrong_use() {' "  $1" '  assert_same 1' '  assert_same 1 1' '}' >"$dir/usage_test.sh"

  for mode in --no-parallel --parallel; do
    status=0
    output="$(./bashunit --skip-env-file --no-color "$mode" "$dir/usage_test.sh" 2>&1)" || status=$?

    assert_same "$mode: 1" "$mode: $status"
    assert_contains "✗ Error: Wrong use"$'\n    '"assert_same expects 2 arguments (expected, actual), got 1" "$output"
    assert_contains $'usage_test.sh:3\n    Output:\n      '"$2"$'\n' "$output"
  done
}

function provide_unfinished_output() {
  bashunit::data_set 'printf "Deploying..."' "Deploying..."
  bashunit::data_set 'echo first; printf "  bashunit: "' $'first\n        bashunit: '
}

# The shell of the test cannot know about these.
# @data_provider provide_wrong_uses_in_a_subshell
function test_a_wrong_use_in_a_subshell_after_unfinished_output_fails_the_test() {
  local dir output status=0
  dir="$(bashunit::temp_dir)"
  printf '%s\n' 'function test_wrong_use_below() {' '  printf "Deploying..."' "  $1" '  assert_same 1 1' '}' \
    >"$dir/usage_test.sh"

  output="$(./bashunit --skip-env-file --no-color "$dir/usage_test.sh" 2>&1)" || status=$?

  assert_same 1 "$status"
  assert_contains "✗ Error: Wrong use below"$'\n    '"assert_same expects 2 arguments (expected, actual), got 1" \
    "$output"
  assert_contains $'    Output:\n      Deploying...' "$output"
}

function provide_wrong_uses_in_a_subshell() {
  bashunit::data_set '(assert_same 1)'
  bashunit::data_set 'true | assert_same 1'
  bashunit::data_set 'echo " bashunit: assertion usage error: quoted"; (assert_same 1)'
}

function test_a_wrong_use_in_a_hook_after_unfinished_output_names_the_reason() {
  local dir output status=0
  dir="$(bashunit::temp_dir)"
  printf '%s\n' 'function set_up_before_script() {' '  printf "Starting..."' '  assert_same 1' '}' \
    'function test_after_wrong_hook() { assert_same 1 1; }' >"$dir/usage_test.sh"

  output="$(./bashunit --skip-env-file --no-color "$dir/usage_test.sh" 2>&1)" || status=$?

  assert_same 1 "$status"
  assert_contains "✗ Error: Set up before script"$'\n    '"assert_same expects 2 arguments (expected, actual), got 1" \
    "$output"
  assert_contains $'    Output:\n      Starting...\n' "$output"
}

# @data_provider provide_ways_to_run
function test_a_wrong_use_outside_a_function_fails_the_run() {
  local dir output status=0
  dir="$(bashunit::temp_dir)"
  printf '%s\n' 'printf "Loading..." >&2' 'assert_same 1' 'function test_after_wrong_line() { assert_same 1 1; }' \
    >"$dir/top_test.sh"

  output="$(./bashunit --skip-env-file --no-color "$1" "$dir/top_test.sh" 2>&1)" || status=$?

  assert_same 1 "$status"
  assert_contains "✗ Error: Cannot load the file"$'\n    '"assert_same expects 2 arguments (expected, actual), got 1" \
    "$output"
  assert_not_contains "Passed: After wrong line" "$output"
}

function provide_ways_to_run() {
  bashunit::data_set --no-parallel
  bashunit::data_set --parallel
}

function test_a_wrong_use_in_tear_down_keeps_the_output_of_the_test() {
  local dir output status=0
  dir="$(bashunit::temp_dir)"
  printf '%s\n' 'function test_with_output() { echo "important detail"; assert_same 1 1; }' \
    'function tear_down() { printf "Cleaning..."; assert_same 1; }' >"$dir/usage_test.sh"

  output="$(./bashunit --skip-env-file --no-color "$dir/usage_test.sh" 2>&1)" || status=$?

  assert_same 1 "$status"
  assert_contains "✗ Error: Tear down"$'\n    '"assert_same expects 2 arguments (expected, actual), got 1" "$output"
  assert_contains $'    Output:\n      important detail\n      Cleaning...\n' "$output"
}

# A test of an assertion captures its message.
function test_a_captured_message_about_a_wrong_use_stays_as_it_is() {
  local dir output status=0
  dir="$(bashunit::temp_dir)"
  printf '%s\n' 'function test_captured_message() {' '  local message; message=$(assert_same 1 2>&1)' \
    '  echo "saw: [$message]"' '  assert_line_count 1 "$message"' "  assert_same 1 2>'$dir/errors'" \
    "  assert_line_count 1 \"\$(cat '$dir/errors')\"" '}' \
    'function set_up() {' '  local message; message=$(assert_same 1 2>&1) || true' \
    '  assert_line_count 1 "$message"' '}' >"$dir/captured_test.sh"

  output="$(./bashunit --skip-env-file --no-color "$dir/captured_test.sh" 2>&1)" || status=$?

  assert_same 0 "$status"
  assert_contains "Tests:      1 passed, 1 total" "$output"
}

# Only the assertion itself makes a test fail, not a text about it.
function test_a_text_about_a_wrong_use_is_only_output() {
  local dir output status=0
  dir="$(bashunit::temp_dir)"
  printf '%s\n' 'function test_text() {' \
    '  echo "got: bashunit: assertion usage error: assert_same expects 2 arguments"' '  assert_same 1 1' '}' \
    >"$dir/text_test.sh"

  output="$(./bashunit --skip-env-file --no-color "$dir/text_test.sh" 2>&1)" || status=$?

  assert_same 0 "$status"
  assert_contains "Tests:      1 passed, 1 total" "$output"
}

# Every command makes the shell itself report an error. The words differ between
# Bash versions and languages, so this runs the command instead of quoting them.
# @data_provider provide_shell_errors
function test_a_shell_error_fails_a_test_that_goes_on() {
  local dir command="$1" output status mode
  dir="$(bashunit::temp_dir)"
  : >"$dir/not_executable"
  printf '#!/no/such/interpreter\n' >"$dir/missing_interpreter"
  chmod +x "$dir/missing_interpreter"
  printf '%s\n' "function test_goes_on() {" "  cd '$dir'" "  $command" "  assert_same 1 1" "}" >"$dir/error_test.sh"

  for mode in --no-parallel --parallel; do
    status=0
    output="$(./bashunit --skip-env-file --no-color "$mode" "$dir/error_test.sh" 2>&1)" || status=$?

    assert_contains "Error: Goes on" "$output"
    assert_same "$mode: 1" "$mode: $status"
  done
}

function provide_shell_errors() {
  bashunit::data_set 'no_such_command'
  if ! bashunit::check_os::is_windows; then
    bashunit::data_set './not_executable'
    bashunit::data_set './missing_interpreter'
  fi
  bashunit::data_set './no_such_file'
  bashunit::data_set 'read -r _ <no_such_file'
  bashunit::data_set 'source ./no_such_file'
  bashunit::data_set 'echo text >&77'
  bashunit::data_set '[ one -lt 2 ]'
  bashunit::data_set '[ one two three four ]'
  bashunit::data_set '[ $empty = text ]'
  bashunit::data_set 'cd ./not_executable'
  bashunit::data_set 'mkdir folder; echo text >folder'
  bashunit::data_set 'eval "if"'
  bashunit::data_set 'echo $((1 +))'
  bashunit::data_set 'echo $((1 / 0))'
  bashunit::data_set 'echo $((08))'
  bashunit::data_set 'words="a b"; echo text >$words'
  bashunit::data_set 'readonly fixed=1; fixed=2 || true'
}

# A program reports its own errors, and a test can expect one of the shell. For a
# language that is not installed, Bash 5 prints a warning with an error text.
function test_an_expected_error_or_a_warning_does_not_fail_a_test() {
  local dir output status=0
  dir="$(bashunit::temp_dir)"
  cat >"$dir/expected_test.sh" <<'SH'
function test_program() {
  cat ./no_such_file
  assert_general_error
}
function test_captured() {
  local output
  output="$(source ./no_such_file 2>&1)"
  assert_contains "no_such_file" "$output"
}
function test_silenced() {
  ./no_such_file 2>/dev/null
  assert_command_not_found
}
function test_language_that_is_not_installed() {
  LC_ALL=xx_XX.UTF-8
  assert_same 1 1
}
SH

  output="$(./bashunit --skip-env-file --no-color --simple "$dir/expected_test.sh" 2>&1)" || status=$?

  assert_same 0 "$status"
  assert_contains "4 passed, 4 total" "$(printf '%s' "$output" | tr -s ' ')"
}

# Bash falls back to the second language, and finds its own messages elsewhere than
# the user. This proves something where Spanish is installed, as in one CI job.
# @data_provider provide_language_settings
function test_a_shell_error_counts_with_special_language_settings() {
  local dir output status=0
  dir="$(bashunit::temp_dir)"
  printf '%s\n' "function test_goes_on() { no_such_command; assert_same 1 1; }" >"$dir/error_test.sh"

  output="$(env LANG=es_ES.UTF-8 LC_ALL=es_ES.UTF-8 "$1" \
    ./bashunit --skip-env-file --no-color "$dir/error_test.sh" 2>&1)" || status=$?

  assert_contains "Error: Goes on" "$output"
  assert_same 1 "$status"
}

function provide_language_settings() {
  bashunit::data_set "LANGUAGE=en_US:es"
  bashunit::data_set "TEXTDOMAINDIR=/no/such/directory"
}
