#!/usr/bin/env bash

# The lookups run for each line, so they are variables with the path in their name. Searching
# in one long text is slow on Bash 3.2.

function tear_down() {
  bashunit::coverage::reset_lookup_namespace "_BASHUNIT_COVLOOKUP_TEST_"
}

function test_a_stored_value_is_read_back() {
  bashunit::coverage::lookup_put "_BASHUNIT_COVLOOKUP_TEST_" "/src/a.sh" "1"

  bashunit::coverage::lookup_get "_BASHUNIT_COVLOOKUP_TEST_" "/src/a.sh"

  assert_same "1" "$_BASHUNIT_COVERAGE_LOOKUP_OUT"
}

function test_an_absent_key_is_a_miss() {
  local ec=0
  bashunit::coverage::lookup_get "_BASHUNIT_COVLOOKUP_TEST_" "/src/never.sh" || ec=$?

  assert_equals "1" "$ec"
  assert_empty "$_BASHUNIT_COVERAGE_LOOKUP_OUT"
}

# Both paths give the same name, so the path is compared as well.
function test_two_paths_sharing_a_key_do_not_answer_for_each_other() {
  bashunit::coverage::lookup_put "_BASHUNIT_COVLOOKUP_TEST_" "/src/a-b.sh" "1"

  local ec=0
  bashunit::coverage::lookup_get "_BASHUNIT_COVLOOKUP_TEST_" "/src/a_b.sh" || ec=$?

  assert_equals "1" "$ec"
}

function test_a_value_with_spaces_survives() {
  bashunit::coverage::lookup_put "_BASHUNIT_COVLOOKUP_TEST_" "/src/a.sh" "/tmp/a dir/a.sh"

  bashunit::coverage::lookup_get "_BASHUNIT_COVLOOKUP_TEST_" "/src/a.sh"

  assert_same "/tmp/a dir/a.sh" "$_BASHUNIT_COVERAGE_LOOKUP_OUT"
}

function test_resetting_a_namespace_drops_its_entries() {
  bashunit::coverage::lookup_put "_BASHUNIT_COVLOOKUP_TEST_" "/src/a.sh" "1"

  bashunit::coverage::reset_lookup_namespace "_BASHUNIT_COVLOOKUP_TEST_"

  local ec=0
  bashunit::coverage::lookup_get "_BASHUNIT_COVLOOKUP_TEST_" "/src/a.sh" || ec=$?
  assert_equals "1" "$ec"
}

# `compgen -v` finds names by their start, so the lookups need a prefix that no setting has.
# The names come from the code, or this would go on to check old ones.
function test_resetting_a_namespace_leaves_the_coverage_config_alone() {
  local original="${_BASHUNIT_COVERAGE_TRACKED_FILES:-}"
  _BASHUNIT_COVERAGE_TRACKED_FILES="/tmp/files.dat"

  local namespaces namespace
  namespaces=$(cat src/coverage/*.sh | sed -n 's/.*::reset_lookup_namespace "\(.*\)"$/\1/p' | sort -u)
  for namespace in $namespaces; do
    bashunit::coverage::reset_lookup_namespace "$namespace"
  done

  local kept="$_BASHUNIT_COVERAGE_TRACKED_FILES"
  _BASHUNIT_COVERAGE_TRACKED_FILES="$original"

  assert_contains "_BASHUNIT_COVLOOKUP_FILE_" "$namespaces"
  assert_same "/tmp/files.dat" "$kept"
}

function hits_fixture() { # $1 = work dir
  _BASHUNIT_COVERAGE_DATA_FILE="$1/coverage.dat"
  mkdir -p "$1"
  {
    printf '%s:2\n' "$1/a.sh"
    printf '%s:2\n' "$1/a.sh"
    printf '%s:5\n' "$1/a.sh"
    printf '%s:9\n' "$1/b.sh"
  } >"$_BASHUNIT_COVERAGE_DATA_FILE"
  printf 'x\ny\nz\n' >"$1/a.sh"
  printf 'x\ny\nz\n' >"$1/b.sh"
  bashunit::coverage::invalidate_hits_aggregation
}

function test_the_aggregation_counts_repeated_events_per_line() {
  local work
  work="$(bashunit::temp_dir)/agg"
  hits_fixture "$work"

  bashunit::coverage::load_hits_by_line "$work/a.sh"

  assert_same "2" "${_BASHUNIT_COVERAGE_HITS_BY_LINE[2]:-}"
  assert_same "1" "${_BASHUNIT_COVERAGE_HITS_BY_LINE[5]:-}"
}

function test_each_file_gets_its_own_block() {
  local work
  work="$(bashunit::temp_dir)/agg2"
  hits_fixture "$work"

  bashunit::coverage::load_hits_by_line "$work/b.sh"

  assert_same "1" "${_BASHUNIT_COVERAGE_HITS_BY_LINE[9]:-}"
  assert_empty "${_BASHUNIT_COVERAGE_HITS_BY_LINE[2]:-}"
}

function test_a_file_with_no_recorded_hits_loads_empty() {
  local work
  work="$(bashunit::temp_dir)/agg3"
  hits_fixture "$work"
  printf 'x\n' >"$work/c.sh"

  bashunit::coverage::load_hits_by_line "$work/c.sh"

  assert_empty "${_BASHUNIT_COVERAGE_HITS_BY_LINE[1]:-}"
}

function test_loading_the_same_file_twice_keeps_the_data() {
  local work
  work="$(bashunit::temp_dir)/agg4"
  hits_fixture "$work"

  bashunit::coverage::load_hits_by_line "$work/a.sh"
  bashunit::coverage::load_hits_by_line "$work/a.sh"

  assert_same "2" "${_BASHUNIT_COVERAGE_HITS_BY_LINE[2]:-}"
}

function test_invalidation_picks_up_records_written_later() {
  local work
  work="$(bashunit::temp_dir)/agg5"
  hits_fixture "$work"
  bashunit::coverage::load_hits_by_line "$work/a.sh"

  printf '%s:7\n' "$work/a.sh" >>"$_BASHUNIT_COVERAGE_DATA_FILE"
  bashunit::coverage::invalidate_hits_aggregation
  bashunit::coverage::load_hits_by_line "$work/a.sh"

  assert_same "1" "${_BASHUNIT_COVERAGE_HITS_BY_LINE[7]:-}"
}

function glob_matches() { # $1 = glob, $2 = candidate
  local matched="no"
  eval "case \"\$2\" in $1) matched=yes ;; esac"
  printf '%s' "$matched"
}

# What the pattern lets through, and not how it is written.
function test_the_trap_glob_admits_a_relative_coverage_path() {
  local original="${BASHUNIT_COVERAGE_PATHS:-}"
  BASHUNIT_COVERAGE_PATHS="src/util"
  bashunit::coverage::build_trap_glob
  local glob="$_BASHUNIT_COVERAGE_TRAP_GLOB"
  BASHUNIT_COVERAGE_PATHS="$original"

  assert_same "yes" "$(glob_matches "$glob" "src/util/str.sh")"
  assert_same "yes" "$(glob_matches "$glob" "./src/util/str.sh")"
  assert_same "yes" "$(glob_matches "$glob" "/anywhere/src/util/str.sh")"
  assert_same "no" "$(glob_matches "$glob" "src/other/str.sh")"
}

# An absolute coverage path still has to admit the relative spellings: the trap
# sees ${BASH_SOURCE[0]} as the source wrote it.
function test_the_trap_glob_of_an_absolute_path_admits_the_relative_form() {
  local original="${BASHUNIT_COVERAGE_PATHS:-}"
  BASHUNIT_COVERAGE_PATHS="$(pwd)/src/util"
  bashunit::coverage::build_trap_glob
  local glob="$_BASHUNIT_COVERAGE_TRAP_GLOB"
  BASHUNIT_COVERAGE_PATHS="$original"

  assert_same "yes" "$(glob_matches "$glob" "$(pwd)/src/util/str.sh")"
  assert_same "yes" "$(glob_matches "$glob" "src/util/str.sh")"
}

function test_the_trap_glob_covers_every_configured_path() {
  local original="${BASHUNIT_COVERAGE_PATHS:-}"
  BASHUNIT_COVERAGE_PATHS="src/util,src/system"
  bashunit::coverage::build_trap_glob
  local glob="$_BASHUNIT_COVERAGE_TRAP_GLOB"
  BASHUNIT_COVERAGE_PATHS="$original"

  assert_same "yes" "$(glob_matches "$glob" "/anywhere/src/util/str.sh")"
  assert_same "yes" "$(glob_matches "$glob" "/anywhere/src/system/io.sh")"
  assert_same "no" "$(glob_matches "$glob" "/anywhere/src/assert/core.sh")"
}

function test_the_trap_glob_admits_a_path_containing_a_space() {
  local original="${BASHUNIT_COVERAGE_PATHS:-}"
  BASHUNIT_COVERAGE_PATHS="my src/util"
  bashunit::coverage::build_trap_glob
  local glob="$_BASHUNIT_COVERAGE_TRAP_GLOB"
  BASHUNIT_COVERAGE_PATHS="$original"

  assert_same "yes" "$(glob_matches "$glob" "my src/util/str.sh")"
  assert_same "no" "$(glob_matches "$glob" "other/util/str.sh")"
}

function test_no_coverage_path_produces_no_glob() {
  local original="${BASHUNIT_COVERAGE_PATHS:-}"
  BASHUNIT_COVERAGE_PATHS=""
  bashunit::coverage::build_trap_glob
  local glob="$_BASHUNIT_COVERAGE_TRAP_GLOB"
  BASHUNIT_COVERAGE_PATHS="$original"

  assert_empty "$glob"
}

function test_the_glob_matches_the_paths_the_trap_will_see() {
  local original="${BASHUNIT_COVERAGE_PATHS:-}"
  BASHUNIT_COVERAGE_PATHS="src/util"
  bashunit::coverage::build_trap_glob
  local glob="$_BASHUNIT_COVERAGE_TRAP_GLOB"
  BASHUNIT_COVERAGE_PATHS="$original"

  # With eval, because a `|` from a variable does not separate two patterns.
  assert_same "yes" "$(glob_matches "$glob" "$(pwd)/src/util/str.sh")"
  assert_same "yes" "$(glob_matches "$glob" "src/util/str.sh")"
  assert_same "yes" "$(glob_matches "$glob" "./src/util/str.sh")"
  assert_same "no" "$(glob_matches "$glob" "/somewhere/else/tests/foo_test.sh")"
}
