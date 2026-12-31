#!/usr/bin/env bash
# shellcheck disable=SC2327
# shellcheck disable=SC2328
# shellcheck disable=SC2329

function test_successful_fail() {
  assert_empty "$(true || bashunit::fail "This cannot fail")"
}

function test_unsuccessful_fail() {
  assert_same "$(bashunit::console_results::print_failure_message \
    "Unsuccessful fail" "Failure message")" \
    "$(bashunit::fail "Failure message")"
}

# @data_provider provider_successful_assert_true
function test_successful_assert_true() {
  # shellcheck disable=SC2086
  assert_empty "$(assert_true $1)"
}

function provider_successful_assert_true() {
  bashunit::data_set true
  bashunit::data_set "true"
  bashunit::data_set 0
}

function test_unsuccessful_assert_true() {
  assert_same "$(bashunit::console_results::print_failed_test "Unsuccessful assert true" \
    "true or 0" \
    "but got " "false")" \
    "$(assert_true false)"
}

function test_unsuccessful_assert_true_with_empty_value() {
  assert_same "$(bashunit::console_results::print_failed_test "Unsuccessful assert true with empty value" \
    "true or 0" \
    "but got " "")" \
    "$(assert_true "")"
}

function test_successful_assert_true_on_function() {
  assert_empty "$(assert_true ls)"
}

function test_run_command_or_eval_runs_alias() {
  shopt -s expand_aliases
  # shellcheck disable=SC2139
  alias bashunit_alias_ok='return 0'

  bashunit::run_command_or_eval "bashunit_alias_ok"

  assert_successful_code "$?"
  unalias bashunit_alias_ok
}

function test_run_command_or_eval_runs_alias_non_zero() {
  shopt -s expand_aliases
  # shellcheck disable=SC2139
  alias bashunit_alias_ko='return 3'

  local exit_code=0
  bashunit::run_command_or_eval "bashunit_alias_ko" || exit_code=$?

  assert_same "3" "$exit_code"
  unalias bashunit_alias_ko
}

function test_run_command_or_eval_runs_function_not_treated_as_alias() {
  bashunit_fn_ok() { return 0; }

  bashunit::run_command_or_eval "bashunit_fn_ok"

  assert_successful_code "$?"
}

function test_run_command_or_eval_name_value_is_not_defined_as_alias() {
  # `alias` would define an alias for "name=value" and succeed.
  local exit_code=0
  bashunit::run_command_or_eval "bashunit_x=1" || exit_code=$?

  local side_effect="absent"
  if alias bashunit_x >/dev/null 2>&1; then
    side_effect="defined"
  fi

  assert_not_same "0" "$exit_code"
  assert_same "absent" "$side_effect"
}

function test_run_command_or_eval_multiword_command_is_not_treated_as_alias() {
  local exit_code=0
  bashunit::run_command_or_eval "bashunit_missing_cmd --flag" || exit_code=$?

  assert_not_same "0" "$exit_code"
}

function test_unsuccessful_assert_true_on_function() {
  assert_same "$(bashunit::console_results::print_failed_test "Unsuccessful assert true on function" \
    "command or function with zero exit code" \
    "but got " "exit code: 2")" \
    "$(assert_true "eval return 2")"
}

# @data_provider provider_successful_assert_false
function test_successful_assert_false() {
  # shellcheck disable=SC2086
  assert_empty "$(assert_false $1)"
}

function provider_successful_assert_false() {
  bashunit::data_set false
  bashunit::data_set "false"
  bashunit::data_set 1
}

function test_unsuccessful_assert_false() {
  assert_same "$(bashunit::console_results::print_failed_test "Unsuccessful assert false" \
    "false or 1" \
    "but got " "true")" \
    "$(assert_false true)"
}

function test_unsuccessful_assert_false_with_empty_value() {
  assert_same "$(bashunit::console_results::print_failed_test "Unsuccessful assert false with empty value" \
    "false or 1" \
    "but got " "")" \
    "$(assert_false "")"
}

function test_successful_assert_false_on_function() {
  assert_empty "$(assert_false "eval return 1")"
}

function test_unsuccessful_assert_false_on_function() {
  assert_same "$(bashunit::console_results::print_failed_test "Unsuccessful assert false on function" \
    "command or function with non-zero exit code" \
    "but got " "exit code: 0")" \
    "$(assert_false "eval return 0")"
}

function test_successful_assert_same() {
  assert_empty "$(assert_same "1" "1")"
}

function test_unsuccessful_assert_same() {
  assert_same "$(bashunit::console_results::print_failed_test "Unsuccessful assert same" "1" "but got " "2")" \
    "$(assert_same "1" "2")"
}

function test_successful_assert_empty() {
  assert_empty "$(assert_empty "")"
}

function test_unsuccessful_assert_empty() {
  assert_same \
    "$(bashunit::console_results::print_failed_test "Unsuccessful assert empty" "1" "to be empty")" \
    "$(assert_empty "1")"
}

function test_assert_same_with_custom_label() {
  assert_same \
    "$(bashunit::console_results::print_failed_test "my custom label" "1" "but got " "2")" \
    "$(assert_same "1" "2" "my custom label")"
}

function test_assert_empty_with_custom_label() {
  assert_same \
    "$(bashunit::console_results::print_failed_test "my custom label" "foo" "to be empty")" \
    "$(assert_empty "foo" "my custom label")"
}

function test_assert_not_empty_with_custom_label() {
  assert_same \
    "$(bashunit::console_results::print_failed_test "my custom label" "" "to not be empty")" \
    "$(assert_not_empty "" "my custom label")"
}

function test_assert_not_same_with_custom_label() {
  assert_same \
    "$(bashunit::console_results::print_failed_test "my custom label" "foo" "to not be" "foo")" \
    "$(assert_not_same "foo" "foo" "my custom label")"
}

# 127 alone tells the reader nothing. It often comes from a `[ ... ]` in quotes, which is taken
# for the name of a command.
function test_assert_true_reports_a_missing_command_by_name() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Assert true reports a missing command by name" \
      "command or function with zero exit code" "but got " \
      "unknown command: definitely_not_a_command")" \
    "$(assert_true "definitely_not_a_command")"
}

function test_assert_true_reports_a_bracket_expression_as_not_found() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Assert true reports a bracket expression as not found" \
      "command or function with zero exit code" "but got " \
      "unknown command: [ -d /tmp ] $_BASHUNIT_ASSERT_EVAL_HINT")" \
    "$(assert_true "[ -d /tmp ]")"
}

function test_assert_true_hints_at_eval_for_a_quoted_compound_command() {
  assert_assertion_fails_with "prefix the string with 'eval '" assert_true "[ -n x ] && true"
}

function test_assert_false_hints_at_eval_for_a_quoted_compound_command() {
  assert_assertion_fails_with "prefix the string with 'eval '" assert_false "[ -z x ] || false"
}

function test_assert_true_does_not_hint_at_eval_when_the_prefix_is_there() {
  bashunit::assert::_describe_exit_code 127 "eval definitely_missing_cmd --flag" 1
  assert_same "unknown command: eval definitely_missing_cmd --flag" "$_BASHUNIT_ASSERT_EXIT_DESC_OUT"
}

function test_exit_description_hints_at_eval_only_for_one_argument_with_spaces() {
  bashunit::assert::_describe_exit_code 127 "[ -d /tmp ]" 1
  assert_same "unknown command: [ -d /tmp ] (pass the command and its arguments unquoted, \
or prefix the string with 'eval ')" "$_BASHUNIT_ASSERT_EXIT_DESC_OUT"

  bashunit::assert::_describe_exit_code 127 "missing_cmd" 1
  assert_same "unknown command: missing_cmd" "$_BASHUNIT_ASSERT_EXIT_DESC_OUT"

  bashunit::assert::_describe_exit_code 127 "missing_cmd --flag" 2
  assert_same "unknown command: missing_cmd --flag" "$_BASHUNIT_ASSERT_EXIT_DESC_OUT"

  bashunit::assert::_describe_exit_code 1 "[ -d /tmp ]" 1
  assert_same "exit code: 1" "$_BASHUNIT_ASSERT_EXIT_DESC_OUT"
}

function test_assert_true_eval_prefix_runs_a_compound_command() {
  assert_empty "$(assert_true "eval [ -d /tmp ] && [ -n x ]")"
}

# 127 is not zero, but it means that the command never ran, for example because of a typo.
function test_assert_false_fails_when_the_command_does_not_exist() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Assert false fails when the command does not exist" \
      "command or function with non-zero exit code" "but got " \
      "unknown command: definitely_not_a_command")" \
    "$(assert_false "definitely_not_a_command")"
}

function test_assert_true_accepts_a_command_with_arguments() {
  assert_empty "$(assert_true test -d /tmp)"
}

function test_assert_true_variadic_fails_when_the_command_fails() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Assert true variadic fails when the command fails" \
      "command or function with zero exit code" "but got " \
      "exit code: 1")" \
    "$(assert_true test -d /definitely/not/a/directory)"
}

function test_assert_false_accepts_a_command_with_arguments() {
  assert_empty "$(assert_false test -d /definitely/not/a/directory)"
}

function test_assert_true_variadic_does_not_re_parse_its_arguments() {
  local dir
  dir=$(bashunit::temp_dir)
  mkdir -p "$dir/two words"

  assert_empty "$(assert_true test -d "$dir/two words")"
}

function test_assert_true_variadic_reports_a_missing_command() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Assert true variadic reports a missing command" \
      "command or function with zero exit code" "but got " \
      "unknown command: definitely_not_a_command --flag")" \
    "$(assert_true definitely_not_a_command --flag)"
}

# assert_equals leaves out colors and control characters, but it must not read `\\` or `\t` as
# an escape.
function test_assert_equals_distinguishes_a_backslash_from_an_escaped_one() {
  # With printf, one backslash against two.
  local bs one two
  # shellcheck disable=SC1003  # a lone backslash is the value under test
  bs="$(printf '\\')"
  one="C:$bs"
  two="C:$bs$bs"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Assert equals distinguishes a backslash from an escaped one" \
      "$one" "but got " "$two")" \
    "$(assert_equals "$one" "$two")"
}

# assert_equals ignores control characters, and no spaces.
function test_assert_equals_ignores_colour_but_not_spaces() {
  local coloured
  coloured="$(printf '\033[31mhello\033[0m')"

  assert_equals "hello" "$coloured"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Assert equals ignores colour but not spaces" \
      "a" "but got " " a ")" \
    "$(assert_equals "a" " a ")"
}

function test_assert_equals_distinguishes_an_escape_sequence_from_the_character() {
  local with_real_tab
  with_real_tab="$(printf 'a\tb')"

  # The failure shows the texts that were compared: the real tab is a control character and gone.
  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Assert equals distinguishes an escape sequence from the character" \
      'a\tb' "but got " "ab")" \
    "$(assert_equals 'a\tb' "$with_real_tab")"
}

function test_assert_matches_an_empty_value_against_an_empty_pattern() {
  assert_empty "$(assert_matches '^$' "" 2>&1)"
  assert_empty "$(assert_matches '.*' "" 2>&1)"
}

function test_assert_not_matches_fails_when_an_empty_value_matches() {
  assert_assertion_fails assert_not_matches '^$' ""
}

function test_assert_matches_still_fails_for_an_empty_value_that_does_not_match() {
  assert_assertion_fails assert_matches 'x' ""
  assert_empty "$(assert_not_matches 'x' "" 2>&1)"
}
