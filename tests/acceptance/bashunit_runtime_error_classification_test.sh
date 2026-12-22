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
