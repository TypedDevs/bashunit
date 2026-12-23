#!/usr/bin/env bash
# shellcheck disable=SC2329

function test_successful_assert_duration_within() {
  assert_empty "$(assert_duration "sleep 0" 5000)"
}

function test_successful_assert_duration_within_fast_command() {
  assert_empty "$(assert_duration "echo hello" 5000)"
}

# Failure paths mock bashunit::duration::measure_ms: they exercise the
# threshold comparison and failure message, not the timing itself, so a real
# `sleep 1` per test only slowed the suite down (#826).
function test_unsuccessful_assert_duration_exceeds_threshold() {
  bashunit::mock bashunit::duration::measure_ms <<<"2000"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Unsuccessful assert duration exceeds threshold" \
      "fake_slow_command" "to take at most 1000 ms, but it took 2000 ms")" \
    "$(assert_duration "fake_slow_command" 1000)"
}

# @data_provider provide_duration_assertions
function test_a_command_that_cannot_run_fails() {
  local file
  file="$(bashunit::temp_file)"

  assert_assertion_fails_with "exit status 127, which Bash uses for a command it cannot find" \
    "$1" "missing_command 1" "$2"
  # Git Bash can run every file.
  if ! bashunit::check_os::is_windows; then
    assert_assertion_fails_with "exit status 126, which Bash uses for a command it cannot execute" \
      "$1" "'$file'" "$2"
  fi
  assert_assertion_fails_with "to run, but it has a syntax error" "$1" "if true; then" "$2"
  assert_assertion_fails_with "to run, but it has a syntax error" "$1" "echo 'one" "$2"
}

# @data_provider provide_duration_assertions
function test_how_a_command_ends_does_not_matter_for_its_duration() {
  # Some systems only have a clock with full seconds.
  bashunit::mock bashunit::clock::now _next_time
  TICKS="$(bashunit::temp_file)"

  assert_assertion_passes "$1" "false" "$2"
  assert_assertion_passes "$1" "exit 3" "$2"
}

# Ten milliseconds later with each call.
function _next_time() {
  echo x >>"$TICKS"
  echo "$(($(wc -l <"$TICKS") * 10000000))"
}

function test_the_duration_of_unusual_commands() {
  function own_command() { [ "$1 $VALUE" = "one two" ]; }
  local VALUE=two command
  for command in "" "# only a comment" "own_command one && sleep 0" $'cat <<X\ntext\nX' "{ sleep 0; }" \
    $'shopt -s extglob\necho !(a)' "echo a \\"; do
    assert_assertion_passes assert_duration "$command" 5000
  done
}

function provide_duration_assertions() {
  bashunit::data_set assert_duration 5000
  bashunit::data_set assert_duration_less_than 5000
  bashunit::data_set assert_duration_greater_than 0
}

function test_successful_assert_duration_less_than() {
  assert_empty "$(assert_duration_less_than "sleep 0" 5000)"
}

function test_unsuccessful_assert_duration_less_than() {
  bashunit::mock bashunit::duration::measure_ms <<<"2000"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Unsuccessful assert duration less than" \
      "fake_slow_command" "to take less than 100 ms, but it took 2000 ms")" \
    "$(assert_duration_less_than "fake_slow_command" 100)"
}

# Keep one success path on a real (short) sleep so measure_ms integration
# stays covered end-to-end. The last-resort date-seconds clock has 1s
# resolution and would measure a sub-second sleep as 0ms, so skip there.
function test_successful_assert_duration_greater_than() {
  bashunit::clock::now_to_slot >/dev/null 2>&1 || true
  if [ "${_BASHUNIT_CLOCK_NOW_IMPL:-}" = "date-seconds" ]; then
    bashunit::skip "clock has 1s resolution" && return
  fi

  assert_empty "$(assert_duration_greater_than "sleep 0.2" 100)"
}

function test_unsuccessful_assert_duration_greater_than() {
  bashunit::mock bashunit::duration::measure_ms <<<"3"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Unsuccessful assert duration greater than" \
      "fake_fast_command" "to take more than 5000 ms, but it took 3 ms")" \
    "$(assert_duration_greater_than "fake_fast_command" 5000)"
}
