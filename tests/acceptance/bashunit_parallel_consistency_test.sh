#!/usr/bin/env bash

# Prints the counts of the last `Tests:` and `Assertions:` lines, because the output can have
# other lines with a number.
# Arguments: $1 - captured output
function summary_counts() {
  local output=$1
  local tests_line assertions_line

  tests_line=$(printf '%s\n' "$output" | "$GREP" -E 'Tests:' | tail -1)
  assertions_line=$(printf '%s\n' "$output" | "$GREP" -E 'Assertions:' | tail -1)

  printf '%s%s' \
    "$(printf '%s\n' "$tests_line" | "$GREP" -oE '[0-9]+ (passed|total)' | tr '\n' ' ')" \
    "$(printf '%s\n' "$assertions_line" | "$GREP" -oE '[0-9]+ (passed|total)' | tr '\n' ' ')"
}

function test_parallel_and_sequential_results_match() {
  local file1=tests/acceptance/fixtures/test_bashunit_when_a_test_passes.sh
  local file2=tests/acceptance/fixtures/test_bashunit_when_a_test_fail.sh
  local file3=tests/acceptance/fixtures/test_bashunit_when_a_execution_error.sh

  local sequential_output
  sequential_output=$(NO_COLOR=1 run_bashunit --no-parallel \
    "$file1" "$file2" "$file3" 2>&1) || true

  local parallel_output
  parallel_output=$(NO_COLOR=1 run_bashunit --parallel \
    "$file1" "$file2" "$file3" 2>&1) || true

  assert_equals "$(summary_counts "$sequential_output")" \
    "$(summary_counts "$parallel_output")"
}

function test_jobs_auto_caps_at_detected_cores_and_matches_sequential() {
  local file1=tests/acceptance/fixtures/test_bashunit_when_a_test_passes.sh
  local file2=tests/acceptance/fixtures/test_bashunit_when_a_test_fail.sh

  local sequential_output
  sequential_output=$(NO_COLOR=1 run_bashunit --no-parallel "$file1" "$file2" 2>&1) || true

  local auto_output
  auto_output=$(NO_COLOR=1 run_bashunit --jobs auto "$file1" "$file2" 2>&1) || true

  assert_equals "$(summary_counts "$sequential_output")" \
    "$(summary_counts "$auto_output")"
}

# A tests/ folder often mirrors the source, so files in different folders share a name. Their
# results must not go into the same place.
function test_parallel_does_not_lose_same_named_files_in_different_dirs() {
  local one=tests/acceptance/fixtures/dup_basename/one/test_dup.sh
  local two=tests/acceptance/fixtures/dup_basename/two/test_dup.sh

  local sequential_output
  sequential_output=$(NO_COLOR=1 run_bashunit --no-parallel "$one" "$two" 2>&1) || true

  local parallel_output
  parallel_output=$(NO_COLOR=1 run_bashunit --parallel "$one" "$two" 2>&1) || true

  # Only the counts, because the spinner leaves control characters in the line.
  local sequential_counts parallel_counts
  sequential_counts=$(summary_counts "$sequential_output")
  parallel_counts=$(summary_counts "$parallel_output")

  assert_same "$sequential_counts" "$parallel_counts"
  # Two empty texts would be equal.
  assert_contains "2 total" "$sequential_counts"
}

function provide_colliding_parallel_paths() {
  bashunit::data_set a/b_test.sh a_b_test.sh
  bashunit::data_set a_/b_test.sh a/_b_test.sh
}

# @data_provider provide_colliding_parallel_paths
function test_parallel_keeps_slashes_and_underscores_distinct() {
  local first="$1" second="$2" dir mode output status
  dir="$(bashunit::temp_dir parallel_slots)"
  first="$dir/$first"
  second="$dir/$second"
  mkdir -p "${first%/*}" "${second%/*}"
  printf 'function %s() { assert_same 1 2; }\n' test_slot_failure >"$first"
  printf 'function %s() { assert_same 1 1; }\n' test_slot_success >"$second"

  for mode in --no-parallel --parallel; do
    status=0
    output=$(NO_COLOR=1 run_bashunit --jobs 1 "$mode" \
      "$first" "$second" 2>&1) || status=$?

    assert_same 1 "$status"
    assert_contains '1 passed, 1 failed, 2 total' "$output"
  done
}

function test_parallel_keeps_hook_capture_paths_distinct() {
  _BASHUNIT_RUNNER_FILE_SLOT=1
  bashunit::runner::hook_output_path set_up
  local first=$_BASHUNIT_RUNNER_HOOK_FILE
  _BASHUNIT_RUNNER_FILE_SLOT=2
  bashunit::runner::hook_output_path set_up

  assert_not_equals "$first" "$_BASHUNIT_RUNNER_HOOK_FILE"
}

function test_parallel_counts_tests_under_a_hidden_relative_dir() {
  local dir runner="$PWD/bashunit" env_file="$PWD/$TEST_ENV_FILE"
  dir="$(bashunit::temp_dir hidden_parallel)"
  local passing=".hidden-tests/hidden_pass_test.sh"
  local failing=".hidden-tests/hidden_fail_test.sh"
  mkdir -p "$dir/.hidden-tests"
  printf 'function test_hidden_pass() { assert_same 1 1; }\n' >"$dir/$passing"
  printf 'function test_hidden_fail() { assert_same 1 2; }\n' >"$dir/$failing"

  local sequential_output
  sequential_output=$(cd "$dir" && NO_COLOR=1 "$runner" --no-parallel --env "$env_file" \
    "$passing" "$failing" 2>&1) || true
  local parallel_output
  parallel_output=$(cd "$dir" && NO_COLOR=1 "$runner" --parallel --env "$env_file" "$passing" "$failing" 2>&1) || true

  local sequential_counts parallel_counts
  sequential_counts=$(summary_counts "$sequential_output")
  parallel_counts=$(summary_counts "$parallel_output")

  assert_same "$sequential_counts" "$parallel_counts"
  # Two empty texts would be equal.
  assert_contains "2 total" "$sequential_counts"
}

function test_parallel_keeps_hidden_and_visible_paths_distinct() {
  local dir runner="$PWD/bashunit" env_file="$PWD/$TEST_ENV_FILE"
  dir="$(bashunit::temp_dir hidden_visible_parallel)"
  mkdir -p "$dir/tests" "$dir/.tests"
  printf 'function test_visible_path_fails() { assert_same 1 2; }\n' >"$dir/tests/example_test.sh"
  printf 'function test_hidden_path_passes() { assert_same 1 1; }\n' >"$dir/.tests/example_test.sh"

  local sequential_output parallel_output sequential_status=0 parallel_status=0
  sequential_output=$(cd "$dir" && NO_COLOR=1 "$runner" --no-parallel --env "$env_file" \
    tests/example_test.sh .tests/example_test.sh 2>&1) || sequential_status=$?
  # With one job, the second file always writes last, so it would replace the results of the first.
  parallel_output=$(cd "$dir" && NO_COLOR=1 "$runner" --parallel --jobs 1 --env "$env_file" \
    tests/example_test.sh .tests/example_test.sh 2>&1) || parallel_status=$?

  assert_same "1" "$sequential_status"
  assert_same "$sequential_status" "$parallel_status"
  assert_same "$(summary_counts "$sequential_output")" "$(summary_counts "$parallel_output")"
  assert_contains "2 total" "$(summary_counts "$parallel_output")"
}

function test_parallel_preserves_result_keys_at_the_filename_limit() {
  local dir runner="$PWD/bashunit" env_file="$PWD/$TEST_ENV_FILE" filename
  dir="$(bashunit::temp_dir parallel_long_path)"
  filename="$(printf '%0247d_test.sh' 0)"
  mkdir -p "$dir/ab"
  printf 'function test_long_path_passes() { assert_same 1 1; }\n' >"$dir/ab/$filename"

  local output status=0
  output=$(cd "$dir" && NO_COLOR=1 "$runner" --parallel --jobs 1 --env "$env_file" \
    "ab/$filename" 2>&1) || status=$?

  assert_same "0" "$status"
  assert_contains "1 passed 1 total" "$(summary_counts "$output")"
}

# Another summary in front must not count.
function test_summary_counts_ignores_a_stray_summary_before_the_real_one() {
  local capture="Tests:      0 total
Assertions: 0 total
Tests:      2 passed, 2 total
Assertions: 2 passed, 2 total"

  assert_same "2 passed 2 total 2 passed 2 total " "$(summary_counts "$capture")"
}

function test_summary_counts_reads_a_plain_run() {
  local capture="Running tests/example_test.sh
Tests:      3 passed, 3 total
Assertions: 5 passed, 5 total"

  assert_same "3 passed 3 total 5 passed 5 total " "$(summary_counts "$capture")"
}

# The teardown runs after the tests of its file, and not beside them.
function test_parallel_runs_tear_down_after_script_after_the_files_tests() {
  local dir fixture
  dir="$(bashunit::temp_dir parallel_file_teardown)"
  fixture="$dir/shared_fixture_test.sh"
  {
    printf 'function set_up_before_script() {\n'
    printf '  : >"$SHARED_FIXTURE"\n'
    printf '}\n'
    printf 'function tear_down_after_script() {\n'
    printf '  rm -f "$SHARED_FIXTURE"\n'
    printf '}\n'
    printf 'function test_reads_the_shared_fixture() {\n'
    printf '  sleep 0.5\n'
    printf '  assert_file_exists "$SHARED_FIXTURE"\n'
    printf '}\n'
  } >"$fixture"

  local sequential_output parallel_output
  sequential_output=$(SHARED_FIXTURE="$dir/sequential.fixture" NO_COLOR=1 \
    run_bashunit --no-parallel "$fixture" 2>&1) || true
  parallel_output=$(SHARED_FIXTURE="$dir/parallel.fixture" NO_COLOR=1 \
    run_bashunit --parallel "$fixture" 2>&1) || true

  local sequential_counts parallel_counts
  sequential_counts=$(summary_counts "$sequential_output")
  parallel_counts=$(summary_counts "$parallel_output")

  assert_same "$sequential_counts" "$parallel_counts"
  # Two failures would be equal.
  assert_contains "1 passed 1 total" "$sequential_counts"
}

# Where parallel mode is not supported, the run prints a warning and goes on. Each of the
# two tests waits for the other one, so in such a run they cannot both pass.
function test_test_files_run_at_the_same_time() {
  local dir name other
  dir="$(bashunit::temp_dir)"
  for name in one two; do
    other=two
    [ "$name" = one ] || other=one
    printf '%s\n' "function test_$name() {" "  local i=0; : >'$dir/$name.started'" \
      "  while [ ! -f '$dir/$other.started' ] && [ \"\$i\" -lt 200 ]; do sleep 0.1; i=\$((i + 1)); done" \
      "  assert_file_exists '$dir/$other.started'" '}' >"$dir/${name}_test.sh"
  done

  local output status=0
  output=$(NO_COLOR=1 run_bashunit --parallel --jobs 2 "$dir" 2>&1) || status=$?

  assert_contains "2 passed, 2 total" "$output (exit status $status)"
  assert_not_contains "Fallback" "$output"
}
