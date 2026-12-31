#!/usr/bin/env bash
set -euo pipefail

# The paths of the reports are checked before the run, but a test can delete their folder.

function set_up() {
  DIR="$(bashunit::temp_dir)"
  mkdir "$DIR/out"
  printf 'function test_deletes_the_folder() { rm -rf "%s/out"; assert_true true; }\n' "$DIR" >"$DIR/a_test.sh"
}

# @data_provider provide_reports
function test_a_report_that_cannot_be_written_fails_the_run() {
  local ec=0 output
  output=$(run_bashunit "$1" "$DIR/out/report" "$DIR/a_test.sh" 2>&1) || ec=$?

  assert_same 1 "$ec"
  assert_contains "1 passed" "$output"
  assert_contains "Error: $2 could not be written: '$DIR/out/report'." "$output"
}

function provide_reports() {
  bashunit::data_set --report-json "JSON report"
  bashunit::data_set --report-junit "JUnit report"
  bashunit::data_set --report-html "HTML report"
  bashunit::data_set --report-tap "TAP report"
  bashunit::data_set --report-md "Markdown report"
  bashunit::data_set --log-gha "GitHub Actions log"
}

function test_a_cobertura_report_that_cannot_be_written_fails_the_run() {
  local ec=0 output
  # Its writer creates a missing folder, but not in place of a file.
  printf 'function test_replaces_the_folder() { rm -rf "%s/out"; : >"%s/out"; assert_true true; }\n' \
    "$DIR" "$DIR" >"$DIR/a_test.sh"

  output=$(run_bashunit --no-coverage-report --coverage-report-cobertura "$DIR/out/report" \
    --coverage-paths "$DIR" "$DIR/a_test.sh" 2>&1) || ec=$?

  assert_same 1 "$ec"
  assert_contains "Error: Coverage Cobertura report could not be written: '$DIR/out/report'." "$output"
}

function test_every_report_fails_and_not_only_the_first() {
  local ec=0 output
  output=$(run_bashunit --parallel --report-json "$DIR/out/json" --report-tap "$DIR/out/tap" \
    --output json "$DIR/a_test.sh" 2>"$DIR/errors") || ec=$?

  assert_same 1 "$ec"
  assert_file_contains "$DIR/errors" "Error: JSON report could not be written"
  assert_file_contains "$DIR/errors" "Error: TAP report could not be written"
  assert_same "{" "${output%%$'\n'*}"
}

# Only one row says that the hook failed, but each test counts as failed.
function test_a_failed_file_hook_does_not_look_like_a_lost_test() {
  {
    printf 'function set_up_before_script() { return 3; }\n'
    printf 'function test_unrun_one() { :; }\nfunction test_unrun_two() { :; }\nfunction test_unrun_three() { :; }\n'
  } >"$DIR/a_test.sh"
  printf 'function test_in_another_file() { assert_true true; }\n' >"$DIR/b_test.sh"

  local output
  output=$(run_bashunit --parallel --report-junit "$DIR/out/junit" "$DIR/a_test.sh" "$DIR/b_test.sh" 2>&1) || true

  assert_contains "3 failed" "$output"
  assert_not_contains "got lost" "$output"
}

function test_a_lost_test_is_noticed_next_to_a_failed_file_hook() {
  {
    printf 'function set_up_before_script() { return 3; }\n'
    printf 'function test_unrun_a() { :; }\nfunction test_unrun_b() { :; }\n'
  } >"$DIR/b_test.sh"
  write_test_file_around 'rm -f "${REPORTS_OUTPUT_PATH:?}"*.record'

  assert_contains "got lost" \
    "$(run_bashunit --parallel --report-junit "$DIR/out/junit" "$DIR/b_test.sh" "$DIR/a_test.sh" 2>&1 || true)"
}

# In a parallel run, the test in the middle waits until another one has left its row: before
# that, there is nothing to lose.
# Arguments: $1 - what the test in the middle does
function write_test_file_around() {
  {
    printf 'function wait_for_a_row() {\n  local i=0\n'
    printf '  [ "$BASHUNIT_PARALLEL_RUN" = true ] || return 0\n'
    printf '  until compgen -G "$REPORTS_OUTPUT_PATH*.record" >/dev/null || [ "$i" -ge 200 ]; do\n'
    printf '    sleep 0.05\n    i=$((i + 1))\n  done\n}\n'
    printf 'function test_before() { assert_true true; }\n'
    printf 'function test_middle() { wait_for_a_row; %s; assert_true true; }\n' "$1"
    printf 'function test_other() { assert_true true; }\n'
  } >"$DIR/a_test.sh"
}

# @data_provider provide_lost_rows
function test_a_parallel_run_fails_when_its_report_lost_tests() {
  # In a run of its own, this names only the folder of that run.
  write_test_file_around "$1"

  local ec=0 output
  output=$(run_bashunit --parallel --report-junit "$DIR/out/junit" "$DIR/a_test.sh" 2>&1) || ec=$?

  assert_same 1 "$ec"
  assert_contains "3 passed" "$output"
  assert_contains "Error: the reports do not have all tests" "$output"
}

function provide_lost_rows() {
  bashunit::data_set 'rm -rf "${_BASHUNIT_RUN_OUTPUT_DIR:?}"'
  bashunit::data_set 'rm -rf "${_BASHUNIT_RUN_OUTPUT_DIR:?}"; mkdir "$_BASHUNIT_RUN_OUTPUT_DIR"'
  bashunit::data_set 'rm -f "${REPORTS_OUTPUT_PATH:?}"*.record'
}

function test_a_parallel_run_that_lost_tests_is_a_failure_in_the_json_output() {
  write_test_file_around 'rm -rf "${_BASHUNIT_RUN_OUTPUT_DIR:?}"'

  assert_contains '"outcome": "tests_failed"' \
    "$(run_bashunit --parallel --output json "$DIR/a_test.sh" 2>/dev/null || true)"
}

# @data_provider provide_complete_runs
function test_a_run_without_its_scratch_folder_passes_when_nothing_is_missing() {
  write_test_file_around 'rm -rf "${_BASHUNIT_RUN_OUTPUT_DIR:?}"'

  local ec=0 output
  output=$(run_bashunit "$@" "$DIR/a_test.sh" 2>&1) || ec=$?

  assert_same 0 "$ec"
  assert_contains "3 passed" "$output"
}

function provide_complete_runs() {
  bashunit::data_set --parallel
  bashunit::data_set --no-parallel --report-junit /dev/null
}

# @data_provider provide_bench_reports
function test_a_benchmark_report_that_cannot_be_written_fails_the_run() {
  printf 'function bench_deletes_the_folder() { rm -rf "%s/out"; }\n' "$DIR" >"$DIR/a_bench.sh"

  local ec=0 output
  output=$(./bashunit bench "$1" "$DIR/out/report" "$DIR/a_bench.sh" 2>&1) || ec=$?

  assert_same 1 "$ec"
  assert_contains "Error: $2 could not be written: '$DIR/out/report'." "$output"
}

function provide_bench_reports() {
  bashunit::data_set --report-json "JSON report"
  bashunit::data_set --report-junit "JUnit report"
  bashunit::data_set --baseline-update "Baseline"
}

# @data_provider provide_reports
function test_a_report_on_a_full_disk_fails_the_run() {
  bashunit::skip_unless "[ -c /dev/full ]" "this system has no /dev/full"
  # The log for GitHub has a line for an incomplete test, and the run still passes.
  printf 'function test_full_disk() { assert_same 1 1; }\nfunction test_later() { bashunit::todo; }\n' \
    >"$DIR/a_test.sh"

  local ec=0 output
  run_bashunit "$1" /dev/null "$DIR/a_test.sh" >/dev/null 2>&1 || ec=$?
  assert_same 0 "$ec"

  output=$(run_bashunit "$1" /dev/full "$DIR/a_test.sh" 2>&1) || ec=$?
  assert_same 1 "$ec"
  assert_contains "Error: $2 could not be written: '/dev/full'." "$output"
}

# @data_provider provide_bench_reports
function test_a_benchmark_report_on_a_full_disk_fails_the_run() {
  bashunit::skip_unless "[ -c /dev/full ]" "this system has no /dev/full"
  printf 'function bench_full_disk() { :; }\n' >"$DIR/a_bench.sh"

  local ec=0 output
  output=$(./bashunit bench "$1" /dev/full "$DIR/a_bench.sh" 2>&1) || ec=$?

  assert_same 1 "$ec"
  assert_contains "Error: $2 could not be written: '/dev/full'." "$output"
}

function test_reports_that_can_be_written_do_not_fail_the_run() {
  printf 'function test_leaves_the_folder() { assert_true true; }\n' >"$DIR/a_test.sh"

  local ec=0 output
  output=$(run_bashunit --report-json "$DIR/out/1" --report-junit "$DIR/out/2" --report-html "$DIR/out/3" \
    --report-tap "$DIR/out/4" --report-md "$DIR/out/5" --log-gha "$DIR/out/6" \
    --coverage-report-cobertura "$DIR/out/7" --coverage-paths "$DIR" --no-coverage-report \
    "$DIR/a_test.sh" 2>&1) || ec=$?

  assert_same 0 "$ec"
  assert_not_contains "could not be written" "$output"
}
