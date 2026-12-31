#!/usr/bin/env bash

# The report has all files of the coverage paths, also those that no test runs.

function set_up() {
  WORK="$(bashunit::temp_dir)/seed"
  mkdir -p "$WORK/src/sub"
  printf 'function ran() {\n  echo "yes"\n}\n' >"$WORK/src/ran.sh"
  printf 'function never() {\n  echo "no"\n}\n' >"$WORK/src/never.sh"
  printf 'function nested() {\n  echo "deep"\n}\n' >"$WORK/src/sub/nested.sh"
  printf 'function helper() {\n  echo "x"\n}\n' >"$WORK/src/helper_test.sh"

  _ORIG_PATHS="${BASHUNIT_COVERAGE_PATHS:-}"
  _ORIG_EXCLUDE="${BASHUNIT_COVERAGE_EXCLUDE:-}"
  _ORIG_COVERAGE="${BASHUNIT_COVERAGE:-false}"
}

function tear_down() {
  BASHUNIT_COVERAGE_PATHS="$_ORIG_PATHS"
  BASHUNIT_COVERAGE_EXCLUDE="$_ORIG_EXCLUDE"
  BASHUNIT_COVERAGE="$_ORIG_COVERAGE"
}

function seed_with() { # $1 = paths, $2 = excludes
  BASHUNIT_COVERAGE="true"
  BASHUNIT_COVERAGE_PATHS="$1"
  BASHUNIT_COVERAGE_EXCLUDE="${2:-}"
  bashunit::coverage::init
  # init does not do it, because a run that only records does not need the list.
  bashunit::coverage::seed_tracked_files
  bashunit::coverage::get_tracked_files
}

function test_a_file_no_test_executed_is_tracked_from_the_start() {
  local tracked
  tracked=$(seed_with "$WORK/src")

  assert_contains "never.sh" "$tracked"
}

function test_seeding_descends_into_subdirectories() {
  local tracked
  tracked=$(seed_with "$WORK/src")

  assert_contains "sub/nested.sh" "$tracked"
}

function test_the_exclude_patterns_remove_a_seeded_file() {
  local tracked
  tracked=$(seed_with "$WORK/src" "*_test.sh")

  assert_not_contains "helper_test.sh" "$tracked"
  assert_contains "never.sh" "$tracked"
}

function test_a_single_file_path_is_seeded() {
  local tracked
  tracked=$(seed_with "$WORK/src/never.sh")

  assert_contains "never.sh" "$tracked"
  assert_not_contains "ran.sh" "$tracked"
}

# With two names for a file, the report would have it twice.
function test_a_seeded_path_is_absolute() {
  local tracked
  tracked=$(seed_with "$WORK/src")

  assert_not_contains "./" "$tracked"
  # $TMPDIR can end in a slash.
  assert_contains "$(bashunit::coverage::normalize_path "$WORK/src/never.sh")" "$tracked"
}

# Such a file counts when a test runs it.
function test_a_file_created_after_seeding_is_not_seeded() {
  local tracked
  tracked=$(seed_with "$WORK/src")
  printf 'function late() { :; }\n' >"$WORK/src/late.sh"

  assert_not_contains "late.sh" "$tracked"
}

function test_no_coverage_paths_seeds_nothing() {
  local tracked
  tracked=$(seed_with "")

  assert_empty "$tracked"
}

function test_the_error_of_a_folder_that_find_cannot_read_is_shown() {
  # shellcheck disable=SC2329 # The mock calls it.
  function find_without_permission() {
    echo "find: private: Permission denied" >&2
    echo "$1/a.sh"
  }
  bashunit::mock find find_without_permission

  assert_contains "find: private: Permission denied" "$(seed_with "$WORK/src" 2>&1)"
}
