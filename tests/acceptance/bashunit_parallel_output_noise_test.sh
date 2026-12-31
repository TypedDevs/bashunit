#!/usr/bin/env bash
set -euo pipefail

# In a pipe, as in each CI log, a parallel run prints what a sequential one does: no control
# characters for a spinner that never drew. The conditions to delete it have to be those of
# bashunit::runner::spinner.

function set_up_before_script() {
  BASHUNIT_BIN="$(pwd)/bashunit"
}

function set_up() {
  WORKDIR="$(bashunit::temp_dir)"
  printf '%s\n' '#!/usr/bin/env bash' 'function test_alpha() { assert_same 1 1; }' \
    >"$WORKDIR/t_test.sh"
}

function _run() { # $@ = flags
  (cd "$WORKDIR" && "$BASHUNIT_BIN" "$@" t_test.sh 2>&1) || true
}

# The same run, only its stdout. A document goes there, and messages to stderr. Bash 3 can
# also write a line of its own to stderr, "wait_for: No record of process <pid>", which would
# stand in front of the document.
function _run_stdout() { # $@ = flags
  (cd "$WORKDIR" && "$BASHUNIT_BIN" "$@" t_test.sh 2>/dev/null) || true
}

function test_a_piped_parallel_run_carries_no_carriage_return() {
  local output
  output="$(_run --parallel)"

  assert_not_contains "$(printf '\r')" "$output"
}

function test_a_piped_parallel_run_that_finds_nothing_carries_no_carriage_return() {
  local output
  output="$(_run --parallel --filter nomatch)"

  assert_not_contains "$(printf '\r')" "$output"
}

function test_the_no_results_notice_does_not_run_into_the_totals_line() {
  local output
  output="$(_run --parallel --filter nomatch | strip_ansi)"

  assert_contains "No tests found" "$output"
  assert_not_contains "No tests found  Tests:" "$output"
}

function test_the_totals_line_is_identical_in_both_modes() {
  local sequential parallel
  sequential="$(_run --no-parallel --filter nomatch | strip_ansi | "$GREP" '^Tests:')"
  parallel="$(_run --parallel --filter nomatch | strip_ansi | "$GREP" '^Tests:')"

  assert_same "$sequential" "$parallel"
}

function test_a_passing_parallel_run_reports_the_totals_cleanly() {
  local output
  output="$(_run --parallel | strip_ansi)"

  assert_contains "1 passed, 1 total" "$output"
  assert_not_contains "No tests found" "$output"
}

function _stop_on_failure_project() {
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' 'function test_fails() { assert_same 1 2; }'
    printf '%s\n' 'function test_passes() { assert_same 1 1; }'
  } >"$WORKDIR/t_test.sh"
}

# The message is for people, so it must not stand in front of a document.
function test_stop_on_failure_keeps_json_output_parseable() {
  _stop_on_failure_project

  local output
  output="$(_run_stdout --parallel --stop-on-failure --output json)"

  assert_not_contains "Stop on failure" "$output"
  assert_same "{" "${output%%$'\n'*}"
}

function test_stop_on_failure_keeps_the_xml_declaration_first() {
  _stop_on_failure_project

  local output
  output="$(_run_stdout --parallel --stop-on-failure --output junit)"

  assert_not_contains "Stop on failure" "$output"
  assert_same '<?xml version="1.0" encoding="UTF-8"?>' "${output%%$'\n'*}"
}

function test_stop_on_failure_still_tells_a_human_and_carries_no_carriage_return() {
  _stop_on_failure_project

  local output
  output="$(_run --parallel --stop-on-failure | strip_ansi)"

  assert_contains "Stop on failure enabled" "$output"
  assert_not_contains "$(printf '\r')" "$output"
}

# bashunit prints a failure with dd, and has to take the one from the start of the run.
function test_a_test_file_with_its_own_dd_still_shows_its_failure() {
  mkdir "$WORKDIR/bin"
  printf '#!/bin/sh\n' >"$WORKDIR/bin/dd"
  chmod +x "$WORKDIR/bin/dd"
  cat >"$WORKDIR/t_test.sh" <<'EOF'
PATH="$PWD/bin:$PATH"
function test_own_dd() { assert_same expected actual; }
EOF

  assert_contains "✗ Failed: Own dd
    Expected 'expected'
    but got  'actual'" "$(_run --parallel --skip-env-file --no-color | sed '/^There was/,$d')"
}
