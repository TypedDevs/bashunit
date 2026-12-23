#!/usr/bin/env bash
set -euo pipefail

# Each path on the command line selects from its own files. One selection used to
# replace the others: tests that were asked for did not run, others ran instead.

function set_up_before_script() {
  BASHUNIT_BIN="$PWD/bashunit"
}

function set_up() {
  DIR="$(bashunit::temp_dir)"
  mkdir "$DIR/sub"
  printf 'function test_%s() { assert_same 1 1; }\n' one two three >"$DIR/a_test.sh"
  printf 'function test_%s() { assert_same 1 1; }\n' four five one_more >"$DIR/b_test.sh"
  printf 'function test_%s() { assert_same 1 1; }\n' six >"$DIR/sub/c_test.sh"
}

function _run() {
  STATUS=0
  OUTPUT="$(cd "$DIR" && "$BASHUNIT_BIN" --skip-env-file --no-color "$@" 2>&1)" || STATUS=$?
}

# Arguments: $1 - "<file>:<test>" for each test that should be listed, $@ - paths
function _assert_selected() {
  local expected=$1 count
  shift

  _run --list "$@"

  assert_same 0 "$STATUS"
  count="$(printf '%s\n' "$expected" | tr ' ' '\n' | grep -c .)"
  assert_same "$(printf '%s\n' "$expected" | tr ' ' '\n')" "$(printf '%s\n' "$OUTPUT" | grep '::' | sed 's/::test_/:/')"
  assert_contains $'\n'"$count test" "$OUTPUT"
}

# @data_provider provide_selections
function test_every_path_selects_its_own_tests() {
  _assert_selected "$@"
}

# The same folder behind a link has the same files, but a link to a file is a file of
# its own.
function test_a_path_can_go_through_a_link() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Git Bash copies instead of linking" && return
  fi
  ln -s sub "$DIR/folder_link"
  ln -s a_test.sh "$DIR/file_link_test.sh"

  _assert_selected "folder_link/c_test.sh:six" folder_link
  _assert_selected "folder_link/c_test.sh:six" folder_link/
  _assert_selected "folder_link/c_test.sh:six" 'folder_li*'
  _assert_selected "folder_link/c_test.sh:six" '*[bk]'
  _assert_selected "sub/c_test.sh:six" sub folder_link
  _assert_selected "sub/c_test.sh:six" sub folder_link/c_test.sh::six
  _assert_selected "a_test.sh:one a_test.sh:two a_test.sh:three file_link_test.sh:one" \
    a_test.sh file_link_test.sh::one
}

function provide_selections() {
  bashunit::data_set "a_test.sh:one b_test.sh:five" a_test.sh::test_one b_test.sh::test_five
  bashunit::data_set "a_test.sh:two b_test.sh:four" a_test.sh:2 b_test.sh:1
  bashunit::data_set "a_test.sh:one a_test.sh:three" a_test.sh::test_one a_test.sh:3
  bashunit::data_set "b_test.sh:one_more" b_test.sh::one
  bashunit::data_set "a_test.sh:one a_test.sh:two a_test.sh:three b_test.sh:five" a_test.sh b_test.sh:2
  bashunit::data_set "a_test.sh:one a_test.sh:two a_test.sh:three" a_test.sh:2 a_test.sh
  bashunit::data_set "a_test.sh:one b_test.sh:one_more" "*_test.sh::one"
  bashunit::data_set "a_test.sh:three" a_test.sh::t --filter three
  bashunit::data_set "a_test.sh:one a_test.sh:two a_test.sh:three" a_test.sh a_test.sh ./a_test.sh
  bashunit::data_set "a_test.sh:one a_test.sh:two" a_test.sh::one ./a_test.sh:2
  bashunit::data_set "a_test.sh:one a_test.sh:two a_test.sh:three" a_test.sh sub/../a_test.sh::one
  bashunit::data_set "a_test.sh:one a_test.sh:two" a_test.sh::one sub/../a_test.sh::two
}

# @data_provider provide_modes
function test_a_selection_applies_in_a_run() {
  _run "$1" a_test.sh::test_one b_test.sh:2 sub/c_test.sh

  assert_same 0 "$STATUS"
  assert_contains "Passed: One" "$OUTPUT"
  assert_contains "Passed: Five" "$OUTPUT"
  assert_contains "Passed: Six" "$OUTPUT"
  assert_contains "Tests:      3 passed, 3 total" "$OUTPUT"
}

# @data_provider provide_modes
function test_a_selection_that_matches_no_test_fails_the_run() {
  _run "$1" a_test.sh::test_onne b_test.sh::test_four

  assert_same 1 "$STATUS"
  assert_contains "✗ Error: Cannot find the test"$'\n'"    No test matches 'a_test.sh::test_onne'" "$OUTPUT"
  assert_contains "Tests:      1 passed, 1 failed, 2 total" "$OUTPUT"
}

function test_a_selection_does_not_match_the_test_of_another_file() {
  _run a_test.sh::one sub/c_test.sh::two

  assert_same 1 "$STATUS"
  assert_contains "No test matches 'sub/c_test.sh::two'" "$OUTPUT"
}

function test_the_hint_of_an_empty_run_knows_the_tests_of_every_file() {
  _run --filter ONE a_test.sh sub/c_test.sh

  assert_same 1 "$STATUS"
  assert_contains "did you mean 'test_one'?" "$OUTPUT"
}

function provide_modes() {
  bashunit::data_set --no-parallel
  bashunit::data_set --parallel
}

function test_a_selection_that_matches_no_test_fails_a_list() {
  _run --list a_test.sh::test_onne b_test.sh::test_four

  assert_same 1 "$STATUS"
  assert_contains "No test matches 'a_test.sh::test_onne'" "$OUTPUT"
  assert_contains "b_test.sh::test_four" "$OUTPUT"
}

function test_a_selection_of_a_folder_does_not_have_to_match_in_every_file() {
  _run .::six a_test.sh::two

  assert_same 0 "$STATUS"
  assert_contains "Passed: Six" "$OUTPUT"
  assert_contains "Passed: Two" "$OUTPUT"
  assert_contains "Tests:      2 passed, 2 total" "$OUTPUT"
}

# The test can be in a file that this run leaves out.
# @data_provider provide_partial_runs
function test_a_selection_of_a_folder_can_match_in_a_file_that_does_not_run() {
  printf 'function test_%s() { assert_same 1 2; }\n' red_one >"$DIR/a_test.sh"

  _run --no-parallel a_test.sh sub >/dev/null
  _run "$@" .::six a_test.sh::red_one b_test.sh::four

  assert_not_contains "Cannot find the test" "$OUTPUT"
  assert_contains "Failed: Red one" "$OUTPUT"
  assert_not_contains "Passed: Six" "$OUTPUT"
}

function provide_partial_runs() {
  bashunit::data_set --shard 1/3
  bashunit::data_set --no-parallel --stop-on-failure
  bashunit::data_set --no-parallel --rerun-failed
}

# @data_provider provide_modes
function test_a_selection_applies_to_a_file_that_changes_the_folder() {
  sed '1s/^/cd sub; /' "$DIR/a_test.sh" >"$DIR/cd_test.sh"

  _run "$1" ./cd_test.sh::two
  assert_contains "Tests:      1 passed, 1 total" "$OUTPUT"

  _run "$1" ./cd_test.sh::typo a_test.sh::one
  assert_same 1 "$STATUS"
  assert_contains "No test matches './cd_test.sh::typo'" "$OUTPUT"
}

function test_the_hint_of_an_empty_run_is_not_about_a_selection_that_matches() {
  _run --tag nope a_test.sh::one

  assert_same 1 "$STATUS"
  assert_contains "No tests found" "$OUTPUT"
  assert_not_contains "No test matches 'one'" "$OUTPUT"
}

function test_a_single_selection_that_matches_no_test_is_an_empty_run() {
  _run a_test.sh::test_onne

  assert_same 1 "$STATUS"
  assert_contains "No tests found" "$OUTPUT"
  assert_contains "No test matches 'test_onne'" "$OUTPUT"
}

# @data_provider provide_reruns
function test_rerun_failed_replays_the_failures_of_the_paths() {
  local expected=$1
  shift
  printf 'function test_%s() { assert_same 1 2; }\n' red_two red_three >"$DIR/a_test.sh"
  printf 'function test_%s() { assert_same 1 2; }\n' red_four >"$DIR/b_test.sh"
  printf 'function test_green() { assert_same 1 1; }\n' >>"$DIR/b_test.sh"
  _run --no-parallel .
  assert_contains "2 passed, 3 failed" "$OUTPUT"

  _run --no-parallel --rerun-failed "$@"

  assert_same "$expected" "$(printf '%s\n' "$OUTPUT" | sed -n 's/^✗ Failed: Red //p' | tr '\n' ' ')"
}

function provide_reruns() {
  bashunit::data_set "two three four "
  bashunit::data_set "two three four " .
  bashunit::data_set "two three " a_test.sh
  bashunit::data_set "four " sub/../b_test.sh sub
  bashunit::data_set "three " a_test.sh::three
  bashunit::data_set "three four " a_test.sh::three ./b_test.sh
}

function test_rerun_failed_runs_paths_without_a_failure_as_a_whole() {
  printf 'function test_%s() { assert_same 1 2; }\n' red_five >"$DIR/a_test.sh"
  _run --no-parallel .

  _run --no-parallel --rerun-failed b_test.sh

  assert_same 0 "$STATUS"
  assert_contains "No previously failing tests recorded in these paths; running all of their tests." "$OUTPUT"
  assert_contains "Tests:      3 passed, 3 total" "$OUTPUT"
}
