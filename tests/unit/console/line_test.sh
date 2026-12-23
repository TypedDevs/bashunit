#!/usr/bin/env bash

# --- print_line ---------------------------------------------------------------

# Bash writes each line of a text on its own, so the failures of two workers could mix.
function test_a_failure_of_a_parallel_run_is_printed_in_one_piece() {
  local mixed
  mixed="$(
    export _BASHUNIT_PARALLEL_ENABLED=true BASHUNIT_SIMPLE_OUTPUT=false
    for worker in 1 2 3 4; do _print_failures "$worker" & done | "$AWK" '
      # Each block has the lines "<name> 1" to "<name> 4".
      $2 != 1 && ($1 != name || $2 != line + 1) { mixed++ }
      { name = $1; line = $2 }
      END { print NR " lines, " mixed + 0 " in the wrong place" }'
  )"

  assert_same "640 lines, 0 in the wrong place" "$mixed"
}

function _print_failures() {
  local i name
  for ((i = 0; i < 40; i++)); do
    name="$1.$i"
    bashunit::console_results::print_line "failed" "$name 1"$'\n'"$name 2"$'\n'"$name 3"$'\n'"$name 4"
  done
}

# --- print_tap_line -----------------------------------------------------------
# Each capture runs in $(...) so mutating _BASHUNIT_TOTAL_TESTS_COUNT never
# leaks into the suite's own counters.

function test_tap_line_successful_strips_colors() {
  local line
  line="$(printf '\033[32m✓ Passed\033[0m: Adds numbers')"

  local out
  out=$(
    _BASHUNIT_TOTAL_TESTS_COUNT=7
    bashunit::console_results::print_tap_line "successful" "$line"
  )

  assert_same "ok 7 - Adds numbers" "$out"
}

function test_tap_line_failure_renders_yaml_block_without_the_header() {
  local line
  line=$'\033[31m✗ Failed\033[0m: Broken thing\n    Expected\n      a\n      b\n    to contain \'c\''

  local out
  out=$(
    _BASHUNIT_TOTAL_TESTS_COUNT=3
    bashunit::console_results::print_tap_line "failed" "$line"
  )

  local expected
  expected=$'not ok 3 - Broken thing\n  ---\n  Expected\n    a\n    b\n  to contain \'c\'\n  ...'
  assert_same "$expected" "$out"
}

function test_tap_line_skipped_with_reason() {
  local out
  out=$(
    _BASHUNIT_TOTAL_TESTS_COUNT=2
    bashunit::console_results::print_tap_line "skipped" "↷ Skipped: Needs jq ('a    b')"$'\n    jq not    installed'
  )

  assert_same "ok 2 - Needs jq ('a    b') # SKIP jq not    installed" "$out"
}

function test_tap_line_skipped_without_reason() {
  local out
  out=$(
    _BASHUNIT_TOTAL_TESTS_COUNT=2
    bashunit::console_results::print_tap_line "skipped" "↷ Skipped: No reason"
  )

  assert_same "ok 2 - No reason # SKIP" "$out"
}

function test_tap_line_incomplete_and_snapshot_and_risky_directives() {
  local out
  out=$(
    _BASHUNIT_TOTAL_TESTS_COUNT=5
    bashunit::console_results::print_tap_line "incomplete" "✒ Incomplete: Pending"
    bashunit::console_results::print_tap_line "incomplete" "✒ Incomplete: Planned"$'\n    in    May'
    bashunit::console_results::print_tap_line "snapshot" "✎ Snapshot: Rendered"
    bashunit::console_results::print_tap_line "risky" "△ Risky: No asserts"
  )

  local expected
  expected=$'ok 5 - Pending # TODO incomplete\nok 5 - Planned # TODO in    May\nok 5 - Rendered # snapshot\n'
  expected="${expected}ok 5 - No asserts # RISKY no assertions"
  assert_same "$expected" "$out"
}

function test_tap_line_unknown_type_is_not_ok() {
  local out
  out=$(
    _BASHUNIT_TOTAL_TESTS_COUNT=9
    bashunit::console_results::print_tap_line "mystery" "?: Something odd"
  )

  assert_same "not ok 9 - Something odd" "$out"
}
