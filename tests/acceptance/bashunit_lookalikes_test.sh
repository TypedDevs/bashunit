#!/usr/bin/env bash
set -euo pipefail

# A function called testLogin or setUp never runs, and the run is green without it.

function set_up_before_script() {
  BASHUNIT_BIN="$PWD/bashunit"
}

function set_up() {
  DIR="$(bashunit::temp_dir)"
}

function _file() {
  local file="$DIR/$1"
  shift
  printf '%s\n' "$@" >"$file"
}

function _run() {
  STATUS=0
  OUTPUT="$(cd "$DIR" && "$BASHUNIT_BIN" --skip-env-file --no-color "$@" 2>"$DIR/errors")" || STATUS=$?
  ERRORS="$(cat "$DIR/errors")"
}

# @data_provider provide_lookalikes
function test_a_function_that_looks_like_a_test_or_hook_is_listed() {
  _file a_test.sh 'function test_real_one() { assert_same 1 1; }' "function $1() { :; }"

  _run a_test.sh

  assert_same 0 "$STATUS"
  assert_contains "There is 1 function that looks like a test or a hook, but does not run:

|a_test.sh:2 $1: did you mean $2?
" "$OUTPUT"
}

function provide_lookalikes() {
  bashunit::data_set testLogin test_login
  bashunit::data_set testUserLogin test_userLogin
  bashunit::data_set test1 test_1
  bashunit::data_set Test_login test_login
  bashunit::data_set TestLogin test_login
  bashunit::data_set TEST_login test_login
  bashunit::data_set test-login test_login
  bashunit::data_set testCafé test_café
  bashunit::data_set setUp set_up
  bashunit::data_set setup set_up
  bashunit::data_set SET_UP set_up
  bashunit::data_set before_each set_up
  bashunit::data_set tearDown tear_down
  bashunit::data_set afterEach tear_down
  bashunit::data_set setUpBeforeScript set_up_before_script
  bashunit::data_set setUpBeforeClass set_up_before_script
  bashunit::data_set before_all set_up_before_script
  bashunit::data_set oneTimeSetUp set_up_before_script
  bashunit::data_set setup_file set_up_before_script
  bashunit::data_set tearDownAfterScript tear_down_after_script
  bashunit::data_set afterAll tear_down_after_script
  bashunit::data_set teardown_suite tear_down_after_script
}

# @data_provider provide_definitions
function test_every_way_to_define_a_function_is_recognized() {
  _file "my login_test.sh" "$1" 'function test_real_way() { assert_same 1 1; }'

  _run "my login_test.sh"

  assert_contains "|my login_test.sh:1 setUp: did you mean set_up?" "$OUTPUT"
}

function provide_definitions() {
  bashunit::data_set 'function setUp { :; }'
  bashunit::data_set 'setUp() { :; }'
  bashunit::data_set $'function setUp()\n{\n  :\n}'
  bashunit::data_set $'setUp ()\n(\n  :\n)'
}

function test_a_name_in_a_comment_behind_code_counts_as_used() {
  _file a_test.sh 'function testOld() { :; } # testOld is no test' 'function test_real_comment() { assert_same 1 1; }'

  _run a_test.sh

  assert_not_contains "testOld" "$OUTPUT"
}

function test_a_function_that_the_bootstrap_calls_is_not_listed() {
  _file boot.sh 'function prepare() { setup; }'
  _file a_test.sh 'function setup() { :; }' 'function test_real_boot() { prepare; assert_same 1 1; }'

  _run --env boot.sh a_test.sh

  assert_same 0 "$STATUS"
  assert_not_contains " setup:" "$OUTPUT"
}

function test_a_failing_run_lists_them_and_stays_red() {
  _file a_test.sh 'function setUp() { :; }' 'function test_real_red() { assert_same 1 2; }'

  _run a_test.sh

  assert_same 1 "$STATUS"
  assert_contains "|a_test.sh:1 setUp: did you mean set_up?" "$OUTPUT"
}

function test_other_functions_are_not_listed() {
  _file a_test.sh 'function set_up() { setup; }' 'function tear_down() { :; }' \
    'function set_up_before_script() { :; }' 'function tear_down_after_script() { :; }' \
    'function setup() { trap teardown EXIT; }' 'function teardown() { :; }' \
    'function testdata_path() { :; }' 'function tester() { :; }' 'function setup_database() { :; }' \
    'function before_deploy() { :; }' 'function testHelper() { :; }' 'function one_more() { :; }' \
    'function test_real_two() { testHelper; assert_same 1 1; }' "TEXT='" 'function testInText() { :; }' "'"

  _run a_test.sh

  assert_same 0 "$STATUS"
  assert_not_contains "looks like" "$OUTPUT$ERRORS"
  assert_not_contains "look like" "$OUTPUT$ERRORS"
}

function test_a_function_that_only_mentions_itself_is_listed() {
  _file a_test.sh 'function setUp() { :; }' 'function setUp() { :; }' \
    'function testAgain() { [ "$1" = 0 ] || testAgain 0; }' 'function test_real_ten() { assert_same 1 1; }'

  _run a_test.sh

  assert_contains "|a_test.sh:1 setUp: did you mean set_up?
|a_test.sh:3 testAgain: did you mean test_again?
" "$OUTPUT"
}

function test_a_file_does_not_use_the_function_of_another_one_with_the_same_name() {
  _file a_test.sh 'function setup() { :; }' 'function test_real_thirteen() { setup; assert_same 1 1; }'
  _file b_test.sh 'function setup() { :; }' 'function test_real_fourteen() { assert_same 1 1; }'

  _run a_test.sh b_test.sh

  assert_contains "There is 1 function that looks like" "$OUTPUT"
  assert_contains "|b_test.sh:1 setup: did you mean set_up?" "$OUTPUT"
}

function test_a_function_that_another_test_file_mentions_is_not_listed() {
  _file a_test.sh 'function testShared() { :; }' 'function test_real_eleven() { assert_same 1 1; }'
  _file b_test.sh 'function test_real_twelve() { assert_successful_code "$(command -v testShared)"; }'

  _run a_test.sh b_test.sh

  assert_not_contains "testShared" "$OUTPUT"
}

# Code that the file loads can call it, or have a function with that name to replace.
function test_a_function_that_loaded_code_calls_is_not_listed() {
  _file lib.sh 'function install() { setup; }' 'function other() { :; }'
  _file a_test.sh 'source ./lib.sh' 'function setup() { :; }' 'function teardown() { :; }' \
    'function test_real_seven() { assert_same 1 1; }'

  _run a_test.sh

  assert_not_contains " setup:" "$OUTPUT"
  assert_contains "|a_test.sh:3 teardown: did you mean tear_down?" "$OUTPUT"
}

# awk takes an argument such as x=1_test.sh for a variable, and then reads stdin.
function test_a_file_with_an_equals_sign_in_its_name_is_read() {
  _file x=1_test.sh 'function test_real_eight() { assert_same 1 1; }' 'function testNine() { :; }'

  _run x=1_test.sh < <(printf 'function setUp() { :; }\n')

  assert_same 0 "$STATUS"
  assert_contains "|x=1_test.sh:2 testNine: did you mean test_nine?" "$OUTPUT"
}

# @data_provider provide_modes
function test_lookalikes_of_all_files_are_listed_in_order() {
  _file a_test.sh 'function setUp() { :; }' 'function test_real_three() { assert_same 1 1; }' \
    'function testB() { :; }' 'function testA() { :; }'
  _file b_test.sh 'function setUp() { :; }' 'function test_real_four() { assert_same 1 1; }'

  _run "$1" .

  assert_same 0 "$STATUS"
  assert_contains "There are 4 functions that look like a test or a hook, but do not run:

|./a_test.sh:1 setUp: did you mean set_up?
|./a_test.sh:3 testB: did you mean test_b?
|./a_test.sh:4 testA: did you mean test_a?
|./b_test.sh:1 setUp: did you mean set_up?
" "$OUTPUT"
}

function provide_modes() {
  bashunit::data_set --no-parallel
  bashunit::data_set --parallel
  bashunit::data_set --simple
}

function test_a_run_that_finds_no_test_lists_them_too() {
  _file a_test.sh 'function testLoginOnly() { assert_same 1 1; }'

  _run --filter testLoginOnly a_test.sh

  assert_same 1 "$STATUS"
  assert_contains "|a_test.sh:1 testLoginOnly: did you mean test_loginOnly?" "$OUTPUT"
  assert_contains "No tests found" "$OUTPUT"
}

function test_a_run_of_some_tests_does_not_list_them() {
  _file a_test.sh 'function test_real_five() { assert_same 1 1; }' 'function testNotAsked() { :; }'

  _run a_test.sh::test_real_five
  assert_not_contains "looks like" "$OUTPUT$ERRORS"

  _run --filter five a_test.sh
  assert_not_contains "looks like" "$OUTPUT$ERRORS"
}

# @data_provider provide_documents
function test_a_document_or_list_stays_as_it_is() {
  _file a_test.sh 'function test_real_six() { assert_same 1 1; }' 'function testNotInDocument() { :; }'

  _run "$@" a_test.sh

  assert_same 0 "$STATUS"
  assert_not_contains "testNotInDocument" "$OUTPUT"
  assert_contains "|a_test.sh:2 testNotInDocument: did you mean test_notInDocument?" "$ERRORS"
}

function provide_documents() {
  bashunit::data_set --output json
  bashunit::data_set --output junit
  bashunit::data_set --output tap
  bashunit::data_set --list
}
