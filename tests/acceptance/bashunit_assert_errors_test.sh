#!/usr/bin/env bash
set -euo pipefail

function set_up() {
  export BASHUNIT_SIMPLE_OUTPUT=false
}

function test_bashunit_assert_subcommand_no_function() {
  local output
  local exit_code
  output=$(./bashunit assert 2>&1) && exit_code=$? || exit_code=$?

  assert_contains "Error: Assert function name or command is required" "$output"
  assert_general_error "" "" "$exit_code"
}

function test_bashunit_assert_subcommand_non_existing_function() {
  local exit_code
  ./bashunit assert non_existing_function 2>&1 && exit_code=$? || exit_code=$?
  assert_command_not_found "" "" "$exit_code"
}

# Bash 3 refuses the negative index `${args[-1]}` of an empty array.
function test_bashunit_assert_subcommand_without_arguments() {
  local output
  local exit_code
  output=$(./bashunit assert equals 2>&1) && exit_code=$? || exit_code=$?

  assert_general_error "" "" "$exit_code"
  assert_not_contains "bad array subscript" "$output"
  assert_contains "equals" "$output"
}

function test_bashunit_assert_subcommand_without_arguments_for_a_code_assertion() {
  local output
  local exit_code
  output=$(./bashunit assert successful_code 2>&1) && exit_code=$? || exit_code=$?

  assert_general_error "" "" "$exit_code"
  assert_not_contains "bad array subscript" "$output"
}

function test_bashunit_assert_subcommand_still_accepts_a_single_argument() {
  local output
  local exit_code
  output=$(./bashunit assert empty "" 2>&1) && exit_code=$? || exit_code=$?

  assert_successful_code "" "" "$exit_code"
}

function test_bashunit_assert_subcommand_failure() {
  local exit_code
  ./bashunit --no-parallel assert equals "foo" "bar" 2>&1 && exit_code=$? || exit_code=$?
  assert_general_error "" "" "$exit_code"
}

# Up to 0.x, `test` had an option for this.
# @data_provider provide_removed_assert_options
function test_the_removed_assert_option_names_the_subcommand() {
  local ec=0 output
  output=$(./bashunit "$@" equals "foo" "foo" 2>&1) || ec=$?

  assert_same 1 "$ec"
  assert_contains "is no option of 'bashunit test' any more. Use 'bashunit assert <function> <args>'." "$output"
}

function provide_removed_assert_options() {
  bashunit::data_set -a
  bashunit::data_set --assert
  bashunit::data_set test --assert
  bashunit::data_set --no-parallel -a
  bashunit::data_set --assert=equals
}

function test_the_removed_assert_option_is_invalid_in_the_json_output() {
  assert_contains '"outcome":"invalid_arguments"' \
    "$(./bashunit --output json --assert equals 1 1 2>/dev/null || true)"
}

# @data_provider provide_env_options
function test_assert_loads_the_file_of_the_env_option() {
  local dir
  dir="$(bashunit::temp_dir)"
  {
    printf 'FROM_BOOT="${1:-none} ${2:-none}"\n'
    printf 'function assert_is_from_boot() { assert_same "$FROM_BOOT" "$1"; }\n'
  } >"$dir/boot.sh"

  local ec=0 option=$1 value="$dir/boot.sh$2"
  if [ "${option%=}" != "$option" ]; then
    ./bashunit assert "$option$value" is_from_boot "$3" 2>&1 || ec=$?
  else
    ./bashunit assert "$option" "$value" is_from_boot "$3" 2>&1 || ec=$?
  fi
  assert_same 0 "$ec"
}

function provide_env_options() {
  bashunit::data_set --env "" "none none"
  bashunit::data_set --boot " a b" "a b"
  bashunit::data_set -e " a" "a none"
  bashunit::data_set --env= " a b" "a b"
  bashunit::data_set --boot= "" "none none"
}

function test_assert_exports_what_the_env_file_sets() {
  local dir
  dir="$(bashunit::temp_dir)"
  printf 'GREETING=hello\n' >"$dir/env"

  assert_same "hello" "$(./bashunit assert --env "$dir/env" 'printenv GREETING' exit_code 0 2>/dev/null)"
}

# @data_provider provide_unusable_env_options
function test_assert_refuses_an_unusable_env_option() {
  local ec=0 output message=$1
  shift
  output=$(./bashunit assert "$@" 2>&1) || ec=$?

  assert_same 1 "$ec"
  assert_contains "$message" "$output"
}

function provide_unusable_env_options() {
  bashunit::data_set "Error: the bootstrap file does not exist: 'typo.sh'." --env typo.sh same 1 1
  bashunit::data_set "Error: --boot requires a value." --boot
  bashunit::data_set "Error: Assert function name or command is required." --env "$TEST_ENV_FILE"
}

function test_assert_gives_a_hint_that_works_for_a_path_with_a_space() {
  local dir output
  dir="$(bashunit::temp_dir)"
  printf 'function assert_is_loaded() { assert_true true; }\n' >"$dir/a b.sh"

  output=$(./bashunit assert --env "$dir/a b.sh" is_loaded 1 2>&1) || true

  assert_contains "Use a path without a space, such as a link to '$dir/a b.sh'." "$output"
  assert_not_contains "BASHUNIT_BOOTSTRAP" "$output"

  ln -s "$dir/a b.sh" "$dir/link.sh"
  local ec=0
  ./bashunit assert --env "$dir/link.sh" is_loaded 1 >/dev/null 2>&1 || ec=$?
  assert_same 0 "$ec"
}

# Behind the name of the function, everything belongs to the assertion.
function test_assert_compares_a_text_that_looks_like_the_env_option() {
  local ec=0
  ./bashunit assert same --env --env >/dev/null 2>&1 || ec=$?

  assert_same 0 "$ec"
}

function test_bashunit_test_help_does_not_show_the_removed_option() {
  assert_not_contains "--assert" "$(./bashunit test --help 2>&1)"
}
