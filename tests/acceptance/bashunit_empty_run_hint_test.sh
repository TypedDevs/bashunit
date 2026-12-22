#!/usr/bin/env bash
set -euo pipefail

# A run without tests says what is missing, and how to get a first test.

function set_up_before_script() {
  BASHUNIT_BIN="$PWD/bashunit"
}

function set_up() {
  DIR="$(bashunit::temp_dir)"
}

function _run() {
  STATUS=0
  OUTPUT="$(cd "$DIR" && "$BASHUNIT_BIN" --skip-env-file --no-color "$@" 2>&1)" || STATUS=$?
}

function test_a_folder_without_test_files_leads_to_init() {
  _run

  assert_same 1 "$STATUS"
  assert_contains $' No tests found \nTest files end in \'test.sh\'. \'bashunit init\' creates one as an example.\n' \
    "$OUTPUT"

  mkdir "$DIR/scripts"
  _run scripts
  assert_contains "'bashunit init'" "$OUTPUT"
}

function test_a_test_file_without_tests_names_the_prefix() {
  printf 'function check_%s() { :; }\n' one >"$DIR/a_test.sh"

  _run a_test.sh

  assert_same 1 "$STATUS"
  assert_contains $' No tests found \nTests are functions whose name starts with \'test_\'.\n' "$OUTPUT"
}

function test_a_missing_default_folder_leads_to_init() {
  _run tests/

  assert_same 1 "$STATUS"
  assert_contains "Error: no such path: 'tests/'. 'bashunit init' creates it with an example." "$OUTPUT"
}

# @data_provider provide_narrowed_runs
function test_a_run_that_was_narrowed_names_the_reason() {
  local hint=$1
  shift
  printf '# @tag slow\nfunction test_%s() { assert_same 1 1; }\n' one >"$DIR/a_test.sh"

  _run "$@"

  assert_same 1 "$STATUS"
  assert_contains $' No tests found \n'"$hint"$'\nTime taken' "$OUTPUT"

  _run --parallel "$@"
  assert_contains $' No tests found \n'"$hint"$'\nTime taken' "$OUTPUT"
}

function provide_narrowed_runs() {
  local left="No test is left after"
  bashunit::data_set "$left '--exclude-tag slow'." --exclude-tag slow a_test.sh
  bashunit::data_set "$left '--exclude-filter one --exclude-filter two'." \
    --exclude-filter one --exclude-filter two a_test.sh
  bashunit::data_set "$left '--shard 2/2'." --shard 2/2 a_test.sh
  # Its tag and its name match, so neither is the only reason.
  bashunit::data_set "$left '--tag slow --exclude-tag slow'." --tag slow --exclude-tag slow a_test.sh
  bashunit::data_set "$left '--filter one --exclude-filter test_one'." \
    --filter one --exclude-filter test_one a_test.sh
  bashunit::data_set "$left '--exclude-tag slow'." --id a_test.sh::test_one --exclude-tag slow
  bashunit::data_set "'a_test.sh' has no test 'test_ona'. Did you mean 'test_one'?" --id a_test.sh::test_ona
  bashunit::data_set "'a_test.sh' has no test 'test_other'." --id a_test.sh::test_other
  bashunit::data_set "No test matches tag 'fast'. Tags in the selected files: slow." --tag fast a_test.sh
  bashunit::data_set "No test matches 'test_onne'. Did you mean 'test_one'?" a_test.sh::test_onne
  bashunit::data_set "No test matches 'onne'. Did you mean 'test_one'?" --filter onne a_test.sh
  # In other test runners, a filter is a regular expression.
  bashunit::data_set \
    "No test matches '^test_one\$'. Filters match the function name, not the title: did you mean 'test_one'?" \
    --filter '^test_one$' a_test.sh
  bashunit::data_set \
    "No test matches 'other'. Filters match the function name (test_...), not the title in the report." \
    --filter other a_test.sh
}

function test_a_title_with_a_typo_leads_to_its_test() {
  printf 'function test_%s() { assert_same 1 1; }\n' greets_a_person says_goodbye >"$DIR/a_test.sh"

  _run --filter "Greets a persn" a_test.sh

  assert_contains "No test matches 'Greets a persn'. Did you mean 'test_greets_a_person'?" "$OUTPUT"
}

# @data_provider provide_runs_without_files
function test_a_folder_without_test_files_is_the_first_reason() {
  mkdir "$DIR/scripts"

  _run "$@" scripts

  assert_contains $' No tests found \nTest files end in \'test.sh\'. ' "$OUTPUT"
}

function provide_runs_without_files() {
  bashunit::data_set --filter login
  bashunit::data_set --tag slow
  bashunit::data_set --exclude-tag slow
}

function test_the_list_of_risky_tests_names_them() {
  _file_with_rows

  _run a_test.sh

  assert_contains $'|1) a_test.sh:3\n|⚠ Risky: Without assertion (\'one\')\n|    Test has no assertions\n' "$OUTPUT"
}

function _file_with_rows() {
  printf '%s\n' 'function rows() { bashunit::data_set one; }' '# @data_provider rows' \
    'function test_without_assertion() { :; }' >"$DIR/a_test.sh"
}
