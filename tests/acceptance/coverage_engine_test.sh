#!/usr/bin/env bash

# The xtrace engine has to give the same report as the DEBUG trap (ADR-009).

TRAP_LCOV=""
XTRACE_LCOV=""
PARALLEL_LCOV=""
FIXTURE_DIR=""

# Per test, because two tests write these at the same time in a parallel run.
function set_up() {
  TRAP_LCOV="$(bashunit::temp_file "lcov-engine-trap")"
  XTRACE_LCOV="$(bashunit::temp_file "lcov-engine-xtrace")"
  PARALLEL_LCOV="$(bashunit::temp_file "lcov-engine-parallel")"
  FIXTURE_DIR="tests/acceptance/fixtures"
}

function _skip_without_xtrace_support() {
  if [ "${BASH_VERSINFO[0]}" -gt 4 ]; then
    return 1
  fi
  if [ "${BASH_VERSINFO[0]}" -eq 4 ] && [ "${BASH_VERSINFO[1]}" -ge 1 ]; then
    return 1
  fi
  bashunit::skip "BASH_XTRACEFD requires Bash 4.1+"
  return 0
}

function _run_fixture_with_engine() {
  local engine="$1"
  local lcov_file="$2"
  local parallel_flag="${3:---no-parallel}"

  BASHUNIT_COVERAGE_ENGINE="$engine" ./bashunit \
    --coverage \
    --coverage-min 0 \
    --coverage-paths "$FIXTURE_DIR/coverage_engine_source.sh" \
    --coverage-exclude "vendor/*" \
    --coverage-report "$lcov_file" \
    "$parallel_flag" \
    "$FIXTURE_DIR/test_coverage_engine.sh" >/dev/null 2>&1
}

function test_xtrace_engine_produces_the_same_lcov_as_the_trap_engine() {
  _skip_without_xtrace_support && return 0

  _run_fixture_with_engine "trap" "$TRAP_LCOV"
  _run_fixture_with_engine "xtrace" "$XTRACE_LCOV"

  assert_not_empty "$(cat "$TRAP_LCOV" 2>/dev/null)"
  assert_files_equals "$TRAP_LCOV" "$XTRACE_LCOV"
}

function test_xtrace_engine_reports_the_same_under_parallel() {
  _skip_without_xtrace_support && return 0

  _run_fixture_with_engine "xtrace" "$XTRACE_LCOV" "--no-parallel"
  _run_fixture_with_engine "xtrace" "$PARALLEL_LCOV" "--parallel"

  assert_not_empty "$(cat "$PARALLEL_LCOV" 2>/dev/null)"
  assert_files_equals "$XTRACE_LCOV" "$PARALLEL_LCOV"
}

function test_trap_engine_still_reports_when_xtrace_is_unavailable() {
  _run_fixture_with_engine "trap" "$TRAP_LCOV"

  local lcov
  lcov="$(cat "$TRAP_LCOV" 2>/dev/null)"
  assert_contains "SF:" "$lcov"
  assert_contains "DA:" "$lcov"
}

# A test file whose test only goes on when the one of the other file runs as well.
function _write_file_that_waits() { # $1 = name, $2 = the other one, $3 = folder
  printf '%s\n' "function ${1}_work() {" '  echo work' '}' >"$3/src/$1.sh"
  printf '%s\n' "source src/$1.sh" "function test_$1() {" '  local i=0' "  : >started_$1" \
    "  while [ ! -f started_$2 ] && [ \"\$i\" -lt 200 ]; do sleep 0.05; i=\$((i + 1)); done" \
    "  assert_same work \"\$(${1}_work)\"" "  ${1}_work" '}' >"$3/$1_test.sh"
}

# @data_provider provide_engines
function test_two_files_at_the_same_time_keep_their_lines_apart() {
  [ "$1" = trap ] || ! _skip_without_xtrace_support || return 0
  local dir root=$PWD
  dir="$(bashunit::temp_dir)"
  mkdir "$dir/src"
  _write_file_that_waits one two "$dir"
  _write_file_that_waits two one "$dir"

  (cd "$dir" && BASHUNIT_COVERAGE_ENGINE="$1" "$root/bashunit" --skip-env-file --parallel --jobs 4 \
    --coverage --coverage-paths src/ --coverage-exclude vendor/ --coverage-report-html html \
    one_test.sh two_test.sh) >/dev/null 2>&1

  assert_same "test_one" "$(_tests_on_page "$dir/html/files/src_one_sh.html")"
  assert_same "test_two" "$(_tests_on_page "$dir/html/files/src_two_sh.html")"
}

# The hooks of the second file run in the shell that has run the tests of the first one.
# @data_provider provide_engines
function test_the_hooks_of_a_file_belong_to_no_test() {
  [ "$1" = trap ] || ! _skip_without_xtrace_support || return 0
  local dir root=$PWD name
  dir="$(bashunit::temp_dir)"
  mkdir "$dir/src"
  printf '%s\n' 'function start() {' '  : start' '}' 'function stop() {' '  : stop' '}' >"$dir/src/hooks.sh"
  for name in one two; do
    printf '%s\n' 'source src/hooks.sh' 'function set_up_before_script() { start; }' \
      'function tear_down_after_script() { stop; }' \
      "function test_$name() { assert_same 1 1; }" >"$dir/${name}_test.sh"
  done

  (cd "$dir" && BASHUNIT_COVERAGE_ENGINE="$1" "$root/bashunit" --skip-env-file --no-parallel \
    --coverage --coverage-paths src/ --coverage-exclude vendor/ --coverage-report-html html \
    one_test.sh two_test.sh) >/dev/null 2>&1

  assert_file_contains "$dir/html/files/src_hooks_sh.html" 'hits-badge">2'
  assert_empty "$(_tests_on_page "$dir/html/files/src_hooks_sh.html")"
}

function provide_engines() {
  bashunit::data_set trap
  bashunit::data_set xtrace
}

# Prints the names of the tests that ran a line of the page.
function _tests_on_page() {
  grep -o 'hits-tooltip-fn">[a-z_]*' "$1" | sed 's/.*>//' | sort -u
}
