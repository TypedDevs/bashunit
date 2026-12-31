#!/usr/bin/env bash
set -euo pipefail

# The DEBUG trap has the coverage paths as patterns of a `case`. The paths themselves must
# be quoted there, or a space makes the trap a syntax error on each line, and only `*` and
# `|` may stay syntax.

function set_up_before_script() {
  BASHUNIT_BIN="$(pwd)/bashunit"
}

# A project whose source directory name contains $1.
function _project_with_dir() { # $1 = directory name
  local dir
  dir="$(bashunit::temp_dir)"
  mkdir -p "$dir/$1"
  printf '%s\n' '#!/usr/bin/env bash' 'function add() { echo $(( $1 + $2 )); }' \
    >"$dir/$1/lib.sh"
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' "source \"./\$COVERAGE_DIR/lib.sh\""
    # Called outside $( ) too: Bash 3.0 does not trace a subshell.
    printf '%s\n' 'function test_add() { add 1 2; assert_same 3 "$(add 1 2)"; }'
  } >"$dir/t_test.sh"
  printf '%s' "$dir"
}

function _run_coverage() { # $1 = project dir, $2 = source dir name
  (cd "$1" && COVERAGE_DIR="$2" "$BASHUNIT_BIN" --no-parallel --coverage \
    --coverage-paths "$2/" t_test.sh 2>&1) || true
}

function test_a_coverage_path_with_a_space_does_not_break_the_trap() {
  local dir
  dir="$(_project_with_dir "my src")"

  local output
  output="$(_run_coverage "$dir" "my src")"

  assert_not_contains "syntax error" "$output"
}

function test_a_coverage_path_with_a_space_keeps_the_test_passing() {
  local dir
  dir="$(_project_with_dir "my src")"

  local output
  output="$(_run_coverage "$dir" "my src" | strip_ansi)"

  assert_contains "1 passed" "$output"
  assert_not_contains "1 failed" "$output"
}

function test_a_coverage_path_with_a_space_still_records_lines() {
  local dir
  dir="$(_project_with_dir "my src")"

  local output
  output="$(_run_coverage "$dir" "my src" | strip_ansi)"

  assert_not_contains "0/  1 lines" "$output"
}

# An apostrophe ends the quotes of the path, so it needs an escape of its own.
function test_a_coverage_path_with_an_apostrophe_does_not_break_the_trap() {
  local dir
  dir="$(_project_with_dir "it's src")"

  local output
  output="$(_run_coverage "$dir" "it's src" | strip_ansi)"

  assert_not_contains "syntax error" "$output"
  assert_contains "1 passed" "$output"
}

# The commands of a subshell get their line after the run, by the path that Bash reported.
function test_a_coverage_path_with_a_tab_records_the_lines_of_a_subshell() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Windows has no tab in a file name" && return
  fi
  if [ "${BASH_VERSINFO[0]}" -eq 3 ] && [ "${BASH_VERSINFO[1]}" -lt 2 ]; then
    bashunit::skip "before Bash 3.2, the DEBUG trap does not reach a subshell" && return
  fi
  local dir
  dir="$(_project_with_dir $'my\tsrc')"
  printf '%s\n' 'source "./$COVERAGE_DIR/lib.sh"' 'function test_sum() { assert_same 3 "$(add 1 2)"; }' \
    >"$dir/t_test.sh"

  assert_contains "1/  1 lines (100%)" "$(_run_coverage "$dir" $'my\tsrc' | strip_ansi)"
}

function test_a_plain_coverage_path_is_unaffected() {
  local dir
  dir="$(_project_with_dir "src")"

  local output
  output="$(_run_coverage "$dir" "src" | strip_ansi)"

  assert_not_contains "syntax error" "$output"
  assert_contains "1 passed" "$output"
}
