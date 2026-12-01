#!/usr/bin/env bash
set -euo pipefail

function set_up_before_script() {
  TEST_ENV_FILE="tests/acceptance/fixtures/.env.default"
}

function test_double_colon_syntax_runs_specific_test() {
  local output
  output=$(./bashunit --no-parallel --env "$TEST_ENV_FILE" \
    "tests/acceptance/fixtures/tests_path/a_test.sh::test_assert_empty")

  assert_contains "1 passed" "$output"
  assert_contains "Assert empty" "$output"
}

function test_double_colon_syntax_with_partial_match() {
  local output
  output=$(./bashunit --no-parallel --env "$TEST_ENV_FILE" \
    "tests/acceptance/fixtures/tests_path/a_test.sh::test_assert")

  assert_contains "2 passed" "$output"
}

function test_line_number_syntax_runs_specific_test() {
  local output
  # Line 4 should be inside test_assert_greater_and_less_than (starts at line 3)
  output=$(./bashunit --no-parallel --env "$TEST_ENV_FILE" \
    "tests/acceptance/fixtures/tests_path/a_test.sh:4")

  assert_contains "passed" "$output"
  assert_contains "Assert greater and less than" "$output"
}

function test_line_number_at_second_function() {
  local output
  # Line 9 should be inside test_assert_empty (starts at line 8)
  output=$(./bashunit --no-parallel --env "$TEST_ENV_FILE" \
    "tests/acceptance/fixtures/tests_path/a_test.sh:9")

  assert_contains "1 passed" "$output"
  assert_contains "Assert empty" "$output"
}

function test_line_number_before_any_test_shows_error() {
  local output
  output=$(./bashunit --no-parallel --env "$TEST_ENV_FILE" \
    "tests/acceptance/fixtures/tests_path/a_test.sh:1" 2>&1) || true

  assert_contains "No test function found" "$output"
}

function test_double_colon_syntax_no_match_runs_nothing() {
  local output
  output=$(./bashunit --no-parallel --env "$TEST_ENV_FILE" \
    "tests/acceptance/fixtures/tests_path/a_test.sh::nonexistent_test" 2>&1) || true

  assert_contains "0 total" "$output"
}

function test_regular_filter_option_still_works() {
  local output
  output=$(./bashunit --no-parallel --env "$TEST_ENV_FILE" \
    --filter "test_assert_empty" "tests/acceptance/fixtures/tests_path/a_test.sh")

  assert_contains "1 passed" "$output"
}

function test_id_selects_exact_function_and_keeps_partial_inline_matching() {
  local fixture output code=0
  fixture=$(bashunit::temp_file)
  printf '%s\n' 'test_id_login() { assert_same yes no; }' \
    'test_id_login_timeout() { assert_same ok ok; }' >"$fixture"

  output=$(./bashunit --no-color --no-parallel --env "$TEST_ENV_FILE" --id "$fixture::test_id_login" 2>&1) || code=$?
  assert_same 1 "$code"
  assert_contains '1 failed, 1 total' "$output"
  output=$(./bashunit --env "$TEST_ENV_FILE" --list --id "$fixture::test_id_login" 2>/dev/null)
  assert_same "$fixture::test_id_login" "$output"
  output=$(./bashunit --env "$TEST_ENV_FILE" --list "$fixture::test_id_login" 2>/dev/null)
  assert_contains "$fixture::test_id_login_timeout" "$output"
}

function test_id_missing_function_preserves_empty_selection_policy() {
  local fixture output code=0
  fixture=$(bashunit::temp_file)
  printf '%s\n' 'test_id_only_longer() { assert_same ok ok; }' >"$fixture"
  output=$(./bashunit --no-parallel --env "$TEST_ENV_FILE" --id "$fixture::test_id_only" 2>&1) || code=$?
  assert_same 1 "$code"
  assert_contains '0 total' "$output"
  output=$(./bashunit --env "$TEST_ENV_FILE" --list --id "$fixture::test_id_only" 2>/dev/null)
  assert_empty "$output"
  ./bashunit --env "$TEST_ENV_FILE" --pass-with-no-tests --id "$fixture::test_id_only" >/dev/null
}

function test_id_runs_all_provider_rows_in_parallel_with_quoted_path() {
  local directory fixture output
  directory=$(bashunit::temp_dir)
  fixture="$directory/login user's test.sh"
  printf '%s\n' 'id_rows() { printf "a\\nb\\n"; }' \
    '# @data_provider id_rows' \
    'test_id_provider() { assert_not_empty "$1"; }' \
    'test_id_provider_longer() { assert_same x y; }' >"$fixture"
  output=$(./bashunit --no-color --env "$TEST_ENV_FILE" --parallel --jobs 2 --id "$fixture::test_id_provider")
  assert_contains '2 passed, 2 total' "$output"
}

function test_id_rejects_missing_malformed_repeated_and_extra_paths() {
  local fixture output code
  fixture='tests/acceptance/fixtures/tests_path/a_test.sh'
  local argument
  for argument in '' "$fixture" "$fixture::" '::test_id' "tests/acceptance/fixtures::test_id"; do
    code=0
    output=$(./bashunit --id "$argument" 2>&1) || code=$?
    assert_same 1 "$code"
    assert_contains 'Error: --id' "$output"
  done
  code=0
  output=$(./bashunit --id "$fixture::test_assert_empty" "$fixture" 2>&1) || code=$?
  assert_same 1 "$code"
  assert_contains 'Error: --id' "$output"
  code=0
  output=$(./bashunit --id "$fixture::test_assert_empty" --id "$fixture::test_assert_empty" 2>&1) || code=$?
  assert_same 1 "$code"
  assert_contains 'Error: --id' "$output"
}

function test_id_intersects_filters_and_does_not_leak_to_child_commands() {
  local fixture output
  fixture=$(bashunit::temp_file)
  printf '%s\n' 'test_id_child_scope() {' \
    '  output=$(./bashunit --list tests/acceptance/fixtures/tests_path/a_test.sh 2>/dev/null)' \
    '  assert_contains "test_assert_empty" "$output"' '}' >"$fixture"
  output=$(./bashunit --env "$TEST_ENV_FILE" --no-parallel --id "$fixture::test_id_child_scope")
  assert_contains '1 passed' "$output"
  output=$(./bashunit --list --filter absent --id "$fixture::test_id_child_scope" 2>/dev/null)
  assert_empty "$output"
}

function test_id_preserves_literal_delimiters_and_globs_in_file_paths() {
  local directory fixture output name
  directory=$(bashunit::temp_dir)
  if bashunit::check_os::is_windows; then
    bashunit::skip "Windows filenames cannot contain colons or asterisks"
    return
  fi
  for name in 'login::special_test.sh' 'login*test.sh' 'login[1]_test.sh' 'login_test.sh:123'; do
    fixture="$directory/$name"
    printf '%s\n' 'test_id_literal_path() { assert_same ok ok; }' >"$fixture"
    output=$(./bashunit --env "$TEST_ENV_FILE" --list --id "$fixture::test_id_literal_path" 2>/dev/null)
    assert_same "$fixture::test_id_literal_path" "$output"
  done
}

function test_id_replaces_suite_paths_for_same_named_functions() {
  local directory binary output
  directory=$(bashunit::temp_dir)
  binary="$PWD/bashunit"
  printf '%s\n' 'test_id_suite_collision() { assert_same ok ok; }' >"$directory/chosen_test.sh"
  printf '%s\n' 'test_id_suite_collision() { assert_same x y; }' >"$directory/other_test.sh"
  printf '%s\n' '[suite:other]' 'paths = other_test.sh' >"$directory/.bashunitrc"
  output=$(cd "$directory" && "$binary" --suite other --list --id 'chosen_test.sh::test_id_suite_collision' 2>/dev/null)
  assert_same 'chosen_test.sh::test_id_suite_collision' "$output"
}

function test_id_selects_a_namespaced_function() {
  local fixture output id code=0
  fixture="$(bashunit::temp_dir)/namespace.sh"
  if ! bash -c 'function probe::namespaced() { :; }; declare -F probe::namespaced' >/dev/null 2>&1; then
    bashunit::skip "This Bash cannot discover namespaced test functions"
    return
  fi
  printf '%s\n' 'function test_id_namespaced::test_login() { assert_same yes no; }' >"$fixture"
  if ! bashunit::check_os::is_windows; then
    printf '%s\n' 'test_login() { assert_same ok ok; }' >"$fixture::test_id_namespaced"
  fi
  id=$(./bashunit --list "$fixture" 2>/dev/null)
  assert_same "$fixture::test_id_namespaced%3A%3Atest_login" "$id"
  output=$(./bashunit --output json --id "$id") || code=$?
  assert_same 1 "$code"
  assert_contains "\"id\": \"$id\"" "$output"
}

function test_id_limits_cached_failures_to_the_selected_file() {
  local dir binary output
  binary="$PWD/bashunit"
  dir=$(bashunit::temp_dir)
  mkdir -p "$dir/tests" "$dir/.bashunit"
  printf '%s\n' 'test_id_cached() { assert_same ok ok; }' >"$dir/tests/one_test.sh"
  cp "$dir/tests/one_test.sh" "$dir/tests/two_test.sh"
  printf '%s\n' 'tests/one_test.sh:test_id_cached' 'tests/two_test.sh:test_id_cached' >"$dir/.bashunit/last-failed"
  output=$(cd "$dir" && "$binary" --list --rerun-failed --id 'tests/one_test.sh::test_id_cached' 2>/dev/null)
  assert_same 'tests/one_test.sh::test_id_cached' "$output"
  local path absolute
  absolute=$(cd "$dir" && pwd)
  for path in './tests/one_test.sh' "$absolute/tests/one_test.sh"; do
    output=$(cd "$dir" && "$binary" --list --rerun-failed --id "$path::test_id_cached" 2>/dev/null)
    assert_same "$path::test_id_cached" "$output"
  done
  (cd "$dir" && "$binary" --id 'tests/one_test.sh::test_id_cached' >/dev/null)
  assert_same 'tests/two_test.sh:test_id_cached' "$(cat "$dir/.bashunit/last-failed")"
}
