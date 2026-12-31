#!/usr/bin/env bash

# The parser behind `--suite`: [suite:<name>] sections of a .bashunitrc.

function set_up() {
  RC="$(bashunit::temp_file)"
  # load() memoizes by path, and every test writes a different file into the
  # same one, so the cache key has to be cleared between them.
  _BASHUNIT_SUITES_LOADED_FILE=""
}

function load_rc() { # $1 = file content
  printf '%s\n' "$1" >"$RC"
  _BASHUNIT_SUITES_LOADED_FILE=""
  bashunit::suites::load "$RC"
}

function test_a_section_collects_its_paths_and_options() {
  load_rc '[suite:unit]
paths = tests/unit tests/functional
parallel = true
test-timeout = 60'

  bashunit::suites::resolve "unit"

  assert_same "tests/unit tests/functional" "$_BASHUNIT_SUITE_PATHS_OUT"
  assert_same "--parallel
--test-timeout
60" "$_BASHUNIT_SUITE_ARGS_OUT"
}

function test_underscores_read_as_dashes() {
  load_rc '[suite:unit]
test_timeout = 60'

  bashunit::suites::resolve "unit"

  assert_contains "--test-timeout" "$_BASHUNIT_SUITE_ARGS_OUT"
}

function test_a_false_value_leaves_the_flag_out() {
  load_rc '[suite:unit]
paths = tests/unit
parallel = false'

  bashunit::suites::resolve "unit"

  assert_empty "$_BASHUNIT_SUITE_ARGS_OUT"
}

function test_a_value_may_contain_spaces() {
  load_rc '[suite:unit]
report-md = a report.md'

  bashunit::suites::resolve "unit"

  assert_same "--report-md
a report.md" "$_BASHUNIT_SUITE_ARGS_OUT"
}

function test_names_lists_every_section_in_order() {
  load_rc '[suite:unit]
paths = tests/unit

[suite:acceptance]
paths = tests/acceptance'

  assert_same "unit
acceptance" "$(bashunit::suites::names)"
}

function test_global_settings_outside_a_section_are_ignored_here() {
  load_rc 'BASHUNIT_SHOW_HEADER=false

[suite:unit]
paths = tests/unit'

  bashunit::suites::resolve "unit"

  assert_same "tests/unit" "$_BASHUNIT_SUITE_PATHS_OUT"
  assert_empty "$_BASHUNIT_SUITE_ARGS_OUT"
}

function test_a_non_suite_section_closes_the_previous_one() {
  load_rc '[suite:unit]
paths = tests/unit

[other]
parallel = true'

  bashunit::suites::resolve "unit"

  assert_empty "$_BASHUNIT_SUITE_ARGS_OUT"
}

function test_a_file_without_sections_defines_no_suite() {
  load_rc 'BASHUNIT_SHOW_HEADER=false'

  assert_empty "$(bashunit::suites::names)"
}

function test_comments_are_skipped() {
  load_rc '[suite:unit]
# a comment
; another comment
paths = tests/unit'

  bashunit::suites::resolve "unit"

  assert_same "tests/unit" "$_BASHUNIT_SUITE_PATHS_OUT"
}

# Two sections with the same name printed it twice, in --list-suites and in the
# unknown-suite error. resolve() takes the first match, so the first occurrence
# is the one a run actually sees.
function test_a_duplicate_section_is_listed_once() {
  load_rc '[suite:dup]
paths = tests/a

[suite:dup]
paths = tests/b

[suite:other]
paths = tests/c'

  assert_same "dup
other" "$(bashunit::suites::names)"
}

# @data_provider provide_suite_values
function test_a_comment_behind_a_value_does_not_count() {
  load_rc "[suite:unit]
filter =$(printf '%b' "$1")"

  bashunit::suites::resolve "unit"

  assert_same $'--filter\n'"$2" "$_BASHUNIT_SUITE_ARGS_OUT"
}

function provide_suite_values() {
  bashunit::data_set ' login  # the slow ones' 'login'
  bashunit::data_set ' login \t\r' 'login'
  bashunit::data_set ' "log in"  # quoted' 'log in'
  bashunit::data_set ' "a # b"' 'a # b'
  bashunit::data_set " 'a # b' # quoted" 'a # b'
  bashunit::data_set ' issue#12' 'issue#12'
  bashunit::data_set '#12' '#12'
  bashunit::data_set ' # nothing' ''
}

function test_a_comment_behind_a_flag_or_the_paths_does_not_count() {
  load_rc '[suite:unit]
paths = tests/unit tests/functional   # fast
parallel = true # four at a time
strict = false # later'

  bashunit::suites::resolve "unit"

  assert_same "tests/unit tests/functional" "$_BASHUNIT_SUITE_PATHS_OUT"
  assert_same "--parallel" "$_BASHUNIT_SUITE_ARGS_OUT"
}
