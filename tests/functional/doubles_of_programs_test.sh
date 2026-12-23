#!/usr/bin/env bash
set -euo pipefail

# An assertion runs in the shell of the test, so it must not call the doubles of the test.

function set_up() {
  DIR="$(bashunit::temp_dir)"
  mkdir "$DIR/empty" "$DIR/full"
  : >"$DIR/full/file"
  printf 'one\ntwo\n' >"$DIR/a"
  cp "$DIR/a" "$DIR/same"
  echo other >"$DIR/other"
  chmod 644 "$DIR/a"
}

# Arguments: $1 - the program and its double, $2 - an assertion that has to pass, $3 - one
# that has to fail
# @data_provider provide_assertions_that_need_a_program
function test_an_assertion_does_not_use_the_double_of_a_program() {
  local program=${1%% *}
  if ! command -v "$program" >/dev/null 2>&1; then
    bashunit::skip "$program is not installed" && return
  fi
  if [ "$program" = stat ] && bashunit::check_os::is_windows; then
    bashunit::skip "Git Bash has no file permissions" && return
  fi

  # shellcheck disable=SC2086 # The name and the rest of the double are words.
  bashunit::mock $1

  eval "assert_assertion_passes $2"
  eval "assert_assertion_fails $3"
}

function provide_assertions_that_need_a_program() {
  bashunit::data_set "awk echo 1" \
    'assert_within_delta 1.5 1.6 0.2' 'assert_within_delta 1.5 2.6 0.2'
  bashunit::data_set "bc echo 1" 'assert_within_delta 1.5 1.6 0.2' 'assert_within_delta 1.5 2.6 0.2'
  bashunit::data_set "cat echo x" \
    'assert_exec "echo hi" --stdout hi' 'assert_exec "echo hi" --stdout x'
  bashunit::data_set "date echo 5" \
    'assert_date_before 2024-01-02 2024-01-01' 'assert_date_equals 2024-01-02 2024-01-03'
  bashunit::data_set "diff true" \
    'assert_files_not_equals "$DIR/a" "$DIR/other"' 'assert_files_equals "$DIR/a" "$DIR/other"'
  bashunit::data_set "diff false" \
    'assert_files_equals "$DIR/a" "$DIR/same"' 'assert_files_not_equals "$DIR/a" "$DIR/same"'
  bashunit::data_set "jq echo 1" \
    "assert_json_equals '{\"a\":1}' '{ \"a\": 1 }'" "assert_json_contains .a 1 '{\"a\":2}'"
  bashunit::data_set "jq echo 1" \
    "assert_json_length 2 . '[4,5]'" "assert_json_key_exists .b '{\"a\":2}'"
  bashunit::data_set "ls true" \
    'assert_is_directory_empty "$DIR/empty"' 'assert_is_directory_empty "$DIR/full"'
  bashunit::data_set "ls echo x" \
    'assert_is_directory_not_empty "$DIR/full"' 'assert_is_directory_not_empty "$DIR/empty"'
  bashunit::data_set "stat echo 600" \
    'assert_file_permissions 644 "$DIR/a"' 'assert_file_permissions 600 "$DIR/a"'
  bashunit::data_set "tr echo a" "assert_matches 'a.*c' \$'a\\nb\\nc'" "assert_matches 'a b' ab"
  bashunit::data_set "tr echo x" \
    'assert_contains_ignore_case B abc' 'assert_contains_ignore_case Z abc'
}

function test_the_call_of_a_spy_is_found_with_a_double_of_sed() {
  bashunit::spy deploy
  deploy staging
  deploy production
  bashunit::mock sed echo wrong

  assert_have_been_called_nth_with 2 deploy production
}

function test_a_snapshot_without_colors_is_recorded_with_a_double_of_sed() {
  bashunit::mock sed echo wrong

  assert_match_snapshot_ignore_colors $'\033[31mred\033[0m' "$DIR/colors.snapshot"

  assert_same "red" "$(cat "$DIR/colors.snapshot")"
}

function test_helpers_do_not_use_the_double_of_a_program() {
  local name
  for name in date dirname basename mktemp tr; do bashunit::mock "$name" echo wrong; done

  assert_same "doubles_of_programs_test.sh" "$(bashunit::current_filename)"
  assert_matches "/functional$" "$(cd "$(bashunit::current_dir)" && pwd)"
  assert_matches "^[0-9-]+ [0-9:]+$" "$(bashunit::current_timestamp)"
  assert_same "----" "$(bashunit::print_line 4)"
  assert_file_exists "$(bashunit::temp_file)"
}

# A stub in PATH is another way to replace a program.
function test_an_assertion_does_not_use_a_stub_in_the_path() {
  mkdir "$DIR/bin"
  printf '#!/bin/sh\necho 5\n' | tee "$DIR/bin/date" "$DIR/bin/diff" >"$DIR/bin/ls"
  chmod +x "$DIR/bin/date" "$DIR/bin/diff" "$DIR/bin/ls"
  local PATH="$DIR/bin:$PATH"

  assert_assertion_passes assert_date_before 2024-01-02 2024-01-01
  assert_assertion_fails assert_files_equals "$DIR/a" "$DIR/other"
  assert_assertion_passes assert_is_directory_empty "$DIR/empty"
}

function test_assertions_find_their_programs_without_a_path() {
  local PATH=/nowhere

  assert_assertion_fails assert_is_directory_empty "$DIR/full"
  assert_assertion_passes assert_files_equals "$DIR/a" "$DIR/same"
}

function test_a_folder_that_cannot_be_listed_is_not_empty() {
  # shellcheck disable=SC2329 # The assertion calls it.
  function bashunit::dependencies::run() { return 127; }

  assert_assertion_fails assert_is_directory_empty "$DIR/full"
}

function test_the_target_of_a_link_is_read_with_a_double_of_readlink() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Git Bash copies instead of links" && return
  fi
  ln -s "$DIR/a" "$DIR/link"
  bashunit::mock readlink echo /elsewhere

  assert_symlink_to "$DIR/a" "$DIR/link"
}

function test_files_that_cannot_be_compared_are_not_different() {
  big="$(printf '%02000000d' 0)"
  export big

  assert_assertion_fails assert_files_not_equals "$DIR/a" "$DIR/same"
}

function test_assertions_work_with_a_read_only_path() {
  readonly PATH

  assert_assertion_fails assert_files_not_equals "$DIR/a" "$DIR/same"
  assert_assertion_passes assert_date_equals 2024-01-02 2024-01-02
}
