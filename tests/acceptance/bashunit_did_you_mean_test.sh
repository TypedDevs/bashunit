#!/usr/bin/env bash
set -euo pipefail

# An error about a name that does not exist also says which one was probably meant.

function set_up_before_script() {
  BASHUNIT_BIN="$PWD/bashunit"
}

function set_up() {
  DIR="$(bashunit::temp_dir)"
  mkdir -p "$DIR/tests/unit"
  printf 'function test_%s() { assert_same 1 1; }\n' one two >"$DIR/tests/unit/login_test.sh"
}

function _run() {
  STATUS=0
  OUTPUT="$(cd "$DIR" && "$BASHUNIT_BIN" "$@" 2>&1)" || STATUS=$?
}

# @data_provider provide_wrong_arguments
function test_a_wrong_argument_gets_a_suggestion() {
  local expected=$1
  shift

  _run "$@"

  assert_not_same 0 "$STATUS"
  assert_contains "$expected" "$OUTPUT"
}

function provide_wrong_arguments() {
  bashunit::data_set "unknown option '--paralel', did you mean '--parallel'?" --paralel tests
  bashunit::data_set "unknown option '--html', did you mean '--report-html'?" test --html out.html
  bashunit::data_set "unknown option '--filtr', did you mean '--filter'?" bench --filtr x
  bashunit::data_set "option '--parallel' takes no value, but got '2'" --parallel=2 tests
  bashunit::data_set "unknown option '-f=one', did you mean '-f one'?" -f=one tests
  bashunit::data_set "unknown option '--fail-fast', did you mean '--stop-on-failure'?" --fail-fast tests
  bashunit::data_set "unknown option '--env-file', did you mean '--env'?" --env-file x.sh tests
  bashunit::data_set "unknown option '--env-file=x.sh', did you mean '--env'?" --env-file=x.sh tests
  bashunit::data_set "unknown option '--report-xml', did you mean '--report-junit'?" --report-xml x.xml tests
  bashunit::data_set "no such path: 'test/unit', did you mean 'tests/unit'?" test/unit
  bashunit::data_set "no such path: './tests/unti/login_test.sh', did you mean './tests/unit/login_test.sh'?" \
    ./tests/unti/login_test.sh
  bashunit::data_set "no such path: 'tests/unit/login', did you mean 'tests/unit/login_test.sh'?" tests/unit/login
  bashunit::data_set "no such path: 'tests/unit/logn_test.sh', did you mean 'tests/unit/login_test.sh'?" \
    tests/unit/logn_test.sh::test_one
  bashunit::data_set "no such path: 'bnech', did you mean 'bashunit bench'?" bnech tests
  bashunit::data_set "Function equal does not exist, did you mean 'equals'?" assert equal 1 1
  bashunit::data_set "Function assert_equal does not exist, did you mean 'assert_equals'?" assert assert_equal 1 1
}

# @data_provider provide_unknown_arguments
function test_an_argument_that_is_like_nothing_gets_no_suggestion() {
  _run "$@"

  assert_not_same 0 "$STATUS"
  assert_not_contains "did you mean" "$OUTPUT"
}

function provide_unknown_arguments() {
  bashunit::data_set --xyzzy
  bashunit::data_set documentation
  bashunit::data_set assert nonsense 1
}

function test_doc_suggests_an_assertion() {
  _run doc equls

  assert_contains "No assertion matches 'equls', did you mean 'equals'?" "$OUTPUT"
}

# Without the words of Bash, which can be in another language.
# @data_provider provide_wrong_names
function test_a_wrong_name_in_a_test_gets_a_suggestion() {
  printf '%s\n' 'function deploy_app() { :; }' "function test_wrong_name() { $1; }" >"$DIR/a_test.sh"

  _run --skip-env-file --no-color a_test.sh

  assert_same 1 "$STATUS"
  assert_contains $'\n'"    ${1%% *}" "$OUTPUT"
  assert_contains ", did you mean '$2'?"$'\n    at a_test.sh:2\n' "$OUTPUT"
}

function provide_wrong_names() {
  bashunit::data_set "assert_equal 1 1" assert_equals
  bashunit::data_set "assertEquals 1 1" assert_equals
  bashunit::data_set "spy date" bashunit::spy
  bashunit::data_set "bashunit::temp_fle" bashunit::temp_file
  bashunit::data_set "deply_app" deploy_app
}

function test_a_missing_program_in_a_test_gets_no_suggestion() {
  printf '%s\n' 'function test_missing_program() { kubectl_x get; }' >"$DIR/a_test.sh"

  _run --skip-env-file --no-color a_test.sh

  assert_contains $'\n    kubectl_x' "$OUTPUT"
  assert_not_contains "did you mean" "$OUTPUT"
}

function test_a_wrong_data_provider_gets_a_suggestion() {
  printf '%s\n' 'function provide_rows() { bashunit::data_set 1; }' '# @data_provider provide_row' \
    'function test_with_rows() { assert_same 1 1; }' >"$DIR/a_test.sh"

  _run --skip-env-file --no-color a_test.sh

  assert_contains "data provider 'provide_row' is not defined, so the test never ran. Did you mean 'provide_rows'?" \
    "$OUTPUT"
}

function test_a_wrong_name_in_a_hook_gets_a_suggestion() {
  printf '%s\n' 'function set_up() { temp_dir; }' 'function test_with_hook() { assert_same 1 1; }' >"$DIR/a_test.sh"

  _run --skip-env-file --no-color a_test.sh

  assert_contains ", did you mean 'bashunit::temp_dir'?" "$OUTPUT"
}

# @data_provider provide_equals_signs
function test_an_option_takes_its_value_behind_an_equals_sign() {
  _run "$@" --skip-env-file --no-color

  assert_same 0 "$STATUS"
  assert_contains "One" "$OUTPUT"
  assert_not_contains "Two" "$OUTPUT"
}

function test_every_file_gets_its_own_suggestion() {
  printf 'function test_%s() { deploy_ap; }\n' first >"$DIR/a_test.sh"
  printf 'function deploy_app() { :; }\nfunction test_%s() { deploy_ap; }\n' second >"$DIR/b_test.sh"

  _run --skip-env-file --no-color a_test.sh b_test.sh

  # Not the text of the error, which comes from Bash in the language of the user.
  local first=${OUTPUT%%"Running b_test.sh"*} second=${OUTPUT#*"Running b_test.sh"}
  assert_contains $'Error: First\n    deploy_ap: ' "$first"
  assert_not_contains "did you mean" "$first"
  assert_contains $'Error: Second\n    deploy_ap: ' "$second"
  assert_contains "did you mean 'deploy_app'?" "$second"
}

# A file or folder with the name of the value would be the path of the run otherwise.
function test_the_value_behind_an_equals_sign_is_never_a_path() {
  printf 'echo "loaded as a test file"\n' >"$DIR/trace.log"

  _run --debug=trace.log tests --skip-env-file --no-color

  assert_same 0 "$STATUS"
  assert_empty "$OUTPUT"
  assert_same 1 "$(grep -c "^✓ Passed: One" "$DIR/trace.log")"
  assert_same 0 "$(grep -c "loaded as a test file" "$DIR/trace.log")"
}

function test_the_ref_behind_an_equals_sign_is_never_a_path() {
  if ! bashunit::dependencies::has_git; then
    bashunit::skip "needs git" && return
  fi
  (cd "$DIR" && git init -q . && mkdir no_ref)

  _run --changed=no_ref tests --skip-env-file --no-color

  assert_same 1 "$STATUS"
  assert_contains "no_ref" "$OUTPUT"
}

function provide_equals_signs() {
  bashunit::data_set --filter=one tests
  bashunit::data_set test tests --filter=one --jobs=2
  bashunit::data_set --id=tests/unit/login_test.sh::test_one
}
