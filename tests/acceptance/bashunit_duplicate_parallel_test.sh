#!/usr/bin/env bash
set -euo pipefail

# Bash keeps only the last of two functions with one name, so a test would be lost. Each
# mode has to find it: a worker of a parallel run cannot set a variable of the main shell.

function duplicate_fixture() {
  local fixture
  fixture="$(bashunit::temp_file duplicate_fns).sh"
  # Written with printf rather than a heredoc so this file does not itself
  # contain two same-named definitions for its own duplicate check to find.
  printf '%s\n' '#!/usr/bin/env bash' >"$fixture"
  printf 'function %s() { assert_same 1 1; }\n' test_twice >>"$fixture"
  printf 'function %s() { assert_same 2 2; }\n' test_twice >>"$fixture"
  printf '%s' "$fixture"
}

function run_mode() { # $1 = --parallel | --no-parallel, $2 = fixture
  local code=0
  local out
  out="$(run_bashunit "$1" "$2" 2>&1)" || code=$?
  printf '%s\n%s' "$code" "$(printf '%s' "$out" | strip_ansi)"
}

function test_parallel_reports_duplicates_like_sequential() {
  local fixture result
  fixture="$(duplicate_fixture)"
  result="$(run_mode --parallel "$fixture")"

  assert_same 1 "${result%%$'\n'*}"
  assert_contains "Duplicate test functions found" "$result"
}

function test_sequential_still_reports_duplicates() {
  local fixture result
  fixture="$(duplicate_fixture)"
  result="$(run_mode --no-parallel "$fixture")"

  assert_same 1 "${result%%$'\n'*}"
  assert_contains "Duplicate test functions found" "$result"
}

function test_the_report_names_the_lines_of_each_definition() {
  local fixture result
  fixture="$(duplicate_fixture)"
  result="$(run_mode --no-parallel "$fixture")"

  assert_contains "test_twice" "$result"
  assert_contains "lines 2, 3" "$result"
}

function test_a_file_without_duplicates_is_unaffected() {
  local fixture
  fixture="$(bashunit::temp_file no_duplicate_fns).sh"
  printf '%s\n' '#!/usr/bin/env bash
function test_alpha() { assert_same 1 1; }
function test_beta() { assert_same 2 2; }' >"$fixture"

  local result
  result="$(run_mode --parallel "$fixture")"

  assert_same 0 "${result%%$'\n'*}"
  assert_not_contains "Duplicate" "$result"
}
