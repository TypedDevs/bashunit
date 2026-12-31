#!/usr/bin/env bash

# --test-timeout and --retry are run-wide, but the need is per test: one
# integration test needs 30s while the other 400 stay strict.

function set_up_before_script() {
  FIXTURE="tests/acceptance/fixtures/test_bashunit_annotations.sh"
  BAD_TIMEOUT="tests/acceptance/fixtures/test_bashunit_annotations_bad_timeout.sh"
  BAD_RETRY="tests/acceptance/fixtures/test_bashunit_annotations_bad_retry.sh"
}

function set_up() {
  COUNTER_FILE="$(bashunit::temp_file)"
  export BASHUNIT_ANNOTATIONS_COUNTER="$COUNTER_FILE"
  printf '0' >"$COUNTER_FILE"
}

function tear_down() {
  unset BASHUNIT_ANNOTATIONS_COUNTER
}

function run_fixture() { # $1 = extra flags, $2 = filter
  # shellcheck disable=SC2086
  NO_COLOR=1 run_bashunit --no-parallel $1 \
    --filter "$2" "$FIXTURE" 2>&1 || true
}

function test_skip_annotation_reports_the_test_skipped_with_its_reason() {
  local output
  output=$(run_fixture "" "test_annotated_skip_never_runs")

  assert_contains "Skipped: Annotated skip never runs" "$output"
  assert_contains "needs a live database" "$output"
  assert_not_contains "unreachable" "$output"
}

function test_skip_annotation_runs_no_hook() {
  local dir
  dir="$(bashunit::temp_dir)"
  printf '%s\n' \
    'function set_up() { echo set_up >>"$LOG"; }' \
    'function tear_down() { echo tear_down >>"$LOG"; }' \
    '# @skip not now' \
    'function test_without_its_hooks() { echo test >>"$LOG"; }' >"$dir/skip_test.sh"

  LOG="$dir/log" run_bashunit --no-parallel "$dir/skip_test.sh" >/dev/null 2>&1 || true

  assert_file_not_exists "$dir/log"
}

function test_skip_annotation_does_not_run_the_data_provider() {
  local dir output
  dir="$(bashunit::temp_dir)"
  printf '%s\n' \
    'function rows() { echo rows >>"$LOG"; no_such_command_docker ps; }' \
    '# @skip needs docker' \
    '# @data_provider rows' \
    'function test_with_rows() { echo test >>"$LOG"; }' >"$dir/rows_test.sh"

  output=$(LOG="$dir/log" NO_COLOR=1 run_bashunit --no-parallel --detailed "$dir/rows_test.sh" 2>&1) || true

  assert_contains "↷ Skipped: With rows    needs docker" "$output"
  assert_contains "1 skipped, 1 total" "$output"
  assert_file_not_exists "$dir/log"
}

function test_skip_annotation_works_without_a_reason_and_on_both_definition_styles() {
  local output
  output=$(run_fixture "" "test_annotated_skip_without_reason")

  assert_contains "Skipped: Annotated skip without reason" "$output"
  assert_contains "1 skipped" "$output"
}

function test_timeout_annotation_kills_a_slow_test_without_a_global_timeout() {
  local output
  output=$(run_fixture "" "test_annotated_timeout_kills_a_slow_test")

  assert_contains "Test timed out after 1s" "$output"
}

function test_timeout_zero_disables_the_global_timeout_for_that_test() {
  local output
  output=$(run_fixture "--test-timeout 1" "test_annotated_timeout_zero")

  assert_contains "1 passed" "$output"
  assert_not_contains "timed out" "$output"
}

function test_retry_annotation_retries_only_that_test() {
  local output
  output=$(run_fixture "" "test_annotated_retry")

  assert_contains "1 passed" "$output"
  assert_same "3" "$(cat "$COUNTER_FILE")"
}

function test_a_blank_line_breaks_the_annotation_block() {
  local output
  output=$(run_fixture "" "test_a_blank_line_breaks")

  assert_contains "1 passed" "$output"
  assert_not_contains "Skipped" "$output"
}

function test_annotations_work_under_parallel() {
  local output
  output=$(NO_COLOR=1 run_bashunit --parallel \
    --filter "test_annotated_skip_never_runs" "$FIXTURE" 2>&1 || true)

  assert_contains "1 skipped" "$output"
  assert_not_contains "unreachable" "$output"
}

function test_a_malformed_timeout_fails_the_run() {
  local ec=0
  local output
  output=$(NO_COLOR=1 run_bashunit --no-parallel "$BAD_TIMEOUT" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "@timeout" "$output"
  assert_contains "abc" "$output"
}

function test_a_malformed_retry_fails_the_run() {
  local ec=0
  local output
  output=$(NO_COLOR=1 run_bashunit --no-parallel "$BAD_RETRY" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "@retry" "$output"
}

function test_an_annotation_with_a_number_that_is_too_large_fails_the_run() {
  local dir ec=0 output
  dir="$(bashunit::temp_dir)"
  printf '# @timeout 99999999999999999999\nfunction test_large_timeout() { assert_true true; }\n' >"$dir/a_test.sh"
  printf '# @retry 1000000000\nfunction test_large_retry() { assert_true true; }\n' >"$dir/b_test.sh"

  output=$(run_bashunit "$dir/a_test.sh" 2>&1) || ec=$?
  assert_general_error "" "" "$ec"
  assert_contains "@timeout '99999999999999999999'" "$output"
  assert_contains "is not a non-negative integer up to 999999999." "$output"

  ec=0
  output=$(run_bashunit "$dir/b_test.sh" 2>&1) || ec=$?
  assert_general_error "" "" "$ec"
  assert_contains "@retry '1000000000'" "$output"
}

function test_an_annotation_reads_leading_zeros_as_decimal() {
  local dir
  dir="$(bashunit::temp_dir)"
  printf '# @timeout 09\n# @retry 08\nfunction test_zeros() { echo run >>"%s"; assert_true false; }\n' \
    "$dir/runs" >"$dir/a_test.sh"

  run_bashunit "$dir/a_test.sh" >/dev/null 2>&1 || true

  assert_same 9 "$(grep -c run "$dir/runs")"
}

# The annotation scan rides on the provider-map pass, so it must not add an awk
# fork per file (#773 budget, guarded by bashunit_run_forks_test.sh).
function test_annotations_combine_with_tags() {
  local output
  output=$(run_fixture "--tag slow" "test_annotated_timeout_kills_a_slow_test")

  assert_contains "Test timed out after 1s" "$output"
}

function run_bad_annotation_fixture() { # $1 = annotation line, $2 = parallel flag
  local dir fixture
  dir="$(bashunit::temp_dir annotation_cleanup)"
  fixture="$dir/bad_annotation_test.sh"
  BAD_ANNOTATION_MARKER="$dir/resource"
  {
    printf 'RESOURCE=""\n'
    printf 'function set_up_before_script() {\n'
    printf '  RESOURCE="$CLEANUP_MARKER"\n'
    printf '  : >"$RESOURCE"\n'
    printf '}\n'
    printf 'function tear_down_after_script() {\n'
    printf '  rm -f "$RESOURCE"\n'
    printf '}\n'
    printf '%s\n' "$1"
    printf 'function test_bad_annotation() { assert_same "ok" "ok"; }\n'
  } >"$fixture"

  BAD_ANNOTATION_EC=0
  BAD_ANNOTATION_OUTPUT=$(CLEANUP_MARKER="$BAD_ANNOTATION_MARKER" NO_COLOR=1 \
    run_bashunit "$2" "$fixture" 2>&1) || BAD_ANNOTATION_EC=$?
}

# A malformed annotation aborts from inside call_test_functions, which used to
# take the file's tear_down_after_script down with it (#1329).
function test_a_malformed_timeout_runs_the_file_teardown() {
  run_bad_annotation_fixture '# @timeout abc' --no-parallel

  assert_general_error "" "" "$BAD_ANNOTATION_EC"
  assert_contains "@timeout 'abc'" "$BAD_ANNOTATION_OUTPUT"
  assert_file_not_exists "$BAD_ANNOTATION_MARKER"
}

function test_a_malformed_timeout_runs_the_file_teardown_under_parallel() {
  run_bad_annotation_fixture '# @timeout abc' --parallel

  assert_general_error "" "" "$BAD_ANNOTATION_EC"
  assert_contains "@timeout 'abc'" "$BAD_ANNOTATION_OUTPUT"
  assert_file_not_exists "$BAD_ANNOTATION_MARKER"
}

function test_a_malformed_retry_runs_the_file_teardown() {
  run_bad_annotation_fixture '# @retry abc' --no-parallel

  assert_general_error "" "" "$BAD_ANNOTATION_EC"
  assert_contains "@retry 'abc'" "$BAD_ANNOTATION_OUTPUT"
  assert_file_not_exists "$BAD_ANNOTATION_MARKER"
}

function test_a_malformed_retry_runs_the_file_teardown_under_parallel() {
  run_bad_annotation_fixture '# @retry abc' --parallel

  assert_general_error "" "" "$BAD_ANNOTATION_EC"
  assert_contains "@retry 'abc'" "$BAD_ANNOTATION_OUTPUT"
  assert_file_not_exists "$BAD_ANNOTATION_MARKER"
}

function run_bad_annotation_alongside_a_passing_file() { # $1 = annotation line
  local dir
  dir="$(bashunit::temp_dir annotation_abort)"
  BAD_ANNOTATION_MARKER="$dir/resource"
  {
    printf 'function set_up_before_script() { : >"$CLEANUP_MARKER"; }\n'
    printf 'function tear_down_after_script() { rm -f "$CLEANUP_MARKER"; }\n'
    printf '%s\n' "$1"
    printf 'function test_bad_annotation_beside_a_good_file() { assert_same "ok" "ok"; }\n'
  } >"$dir/bad_annotation_test.sh"
  printf 'function test_good_beside_a_bad_annotation() { assert_same "ok" "ok"; }\n' \
    >"$dir/good_test.sh"

  # JUnit alongside the console run: the count has to match in both, and the
  # report channel is the half a console-only assertion cannot see. The report
  # goes outside $dir, which is the directory being scanned, and --log-junit has
  # to follow --env: the env file blanks BASHUNIT_LOG_JUNIT as it is parsed, so a
  # flag ahead of it is read and then overwritten.
  BAD_ANNOTATION_JUNIT="$(bashunit::temp_file)"
  BAD_ANNOTATION_EC=0
  BAD_ANNOTATION_OUTPUT=$(CLEANUP_MARKER="$BAD_ANNOTATION_MARKER" NO_COLOR=1 \
    run_bashunit --parallel \
    --log-junit "$BAD_ANNOTATION_JUNIT" "$dir" 2>&1) || BAD_ANNOTATION_EC=$?
}

# Sequentially the abort exits the run. Under --parallel the parent is several
# files ahead, so the worker's abort has to travel to it: without that the run
# reported "All tests passed" and exited 0 over a file that never ran (#1335).
function test_a_malformed_timeout_fails_a_parallel_run_beside_a_passing_file() {
  run_bad_annotation_alongside_a_passing_file '# @timeout abc'

  assert_general_error "" "" "$BAD_ANNOTATION_EC"
  assert_contains "@timeout 'abc'" "$BAD_ANNOTATION_OUTPUT"
  assert_not_contains "All tests passed" "$BAD_ANNOTATION_OUTPUT"
  assert_file_not_exists "$BAD_ANNOTATION_MARKER"
}

function test_a_malformed_retry_fails_a_parallel_run_beside_a_passing_file() {
  run_bad_annotation_alongside_a_passing_file '# @retry abc'

  assert_general_error "" "" "$BAD_ANNOTATION_EC"
  assert_contains "@retry 'abc'" "$BAD_ANNOTATION_OUTPUT"
  assert_not_contains "All tests passed" "$BAD_ANNOTATION_OUTPUT"
}

# #1301 fixed a file-level failure being counted twice: two failed tests in the
# reports against one in the console summary. The abort travels the same channel,
# so it has to stay counted once.
function test_a_malformed_annotation_is_counted_once_under_parallel() {
  run_bad_annotation_alongside_a_passing_file '# @timeout abc'

  assert_contains "1 passed" "$BAD_ANNOTATION_OUTPUT"
  assert_contains "1 failed" "$BAD_ANNOTATION_OUTPUT"
  assert_contains "2 total" "$BAD_ANNOTATION_OUTPUT"

  # The console summary and the reports read different channels, so agreeing here
  # is the whole point: recording the abort in the parent instead of the worker
  # would leave this at one failure and the console at two.
  local junit
  junit=$(cat "$BAD_ANNOTATION_JUNIT")

  assert_contains 'tests="2" failures="1"' "$junit"
  assert_contains 'name="Bad annotation beside a good file"' "$junit"
  assert_contains "is not a non-negative integer" "$junit"
}

function test_metadata_stays_with_its_test_across_files_filters_and_random_order_sequential() {
  run_indexed_metadata_fixture --no-parallel
}

function test_metadata_stays_with_its_test_across_files_filters_and_random_order_parallel() {
  run_indexed_metadata_fixture --parallel
}

function run_indexed_metadata_fixture() {
  local mode=$1 dir output status=0 i
  dir="$(bashunit::temp_dir)"
  printf '%s\n' \
    'function indexed_rows() { printf "%s\n" alpha beta; }' \
    '# @timeout 0' '# @retry 1' '# @data_provider indexed_rows' \
    'function test_indexed_rows() {' \
    '  local marker="$METADATA_MARKERS/$1"' \
    '  printf "%s\n" attempt >>"$marker"' \
    '  assert_same 2 "$(wc -l <"$marker" | tr -d " ")"' \
    '}' \
    '# @skip metadata skip' \
    'function test_indexed_skip() { printf "%s\n" "skip ran" >"$METADATA_MARKERS/unexpected"; }' \
    >"$dir/first_test.sh"
  for ((i = 0; i < 65; i++)); do
    printf '# @timeout 0\n# @data_provider indexed_rows\nfunction metadata_padding_%s() { :; }\n' "$i"
  done >>"$dir/first_test.sh"
  printf '%s\n' \
    'function test_indexed_plain() { assert_same plain plain; }' \
    '# @skip must not carry into a selected test' \
    'function test_indexed_excluded() { assert_same excluded selected; }' \
    >"$dir/second_test.sh"

  output=$(METADATA_MARKERS="$dir" run_bashunit "$mode" \
    --random-order --seed 42 --filter indexed --exclude-filter indexed_excluded \
    "$dir/first_test.sh" "$dir/second_test.sh" 2>&1) || status=$?

  [ "$status" -eq 0 ] || printf '%s\n' "$output"
  assert_same 0 "$status"
  assert_contains '3 passed' "$output"
  assert_contains '1 skipped' "$output"
  assert_same '2' "$(wc -l <"$dir/alpha" | tr -d ' ')"
  assert_same '2' "$(wc -l <"$dir/beta" | tr -d ' ')"
  assert_file_not_exists "$dir/unexpected"
}

function test_annotation_abort_on_a_helper_has_no_rerun_id() {
  local file output status=0
  file="$(bashunit::temp_file)"
  printf '%s\n' '# @retry abc' 'invalid_retry_helper() { :; }' \
    'test_after_invalid_helper() { assert_same ok ok; }' >"$file"
  output=$(./bashunit --parallel --output json "$file" 2>/dev/null) || status=$?
  assert_same 1 "$status"
  assert_contains 'invalid_retry_helper' "$output"
  assert_not_contains '"id":' "$output"
}

function test_annotation_abort_keeps_the_id_in_a_file_with_multiple_tests() {
  local file output status=0
  file="$(bashunit::temp_file)"
  printf '%s\n' '# @retry abc' 'test_bad_retry_id() { :; }' \
    'test_after_bad_retry_id() { assert_same ok ok; }' >"$file"
  output=$(./bashunit --parallel --output json "$file" 2>/dev/null) || status=$?
  assert_same 1 "$status"
  assert_contains "\"id\": \"$file::test_bad_retry_id\"" "$output"
}
