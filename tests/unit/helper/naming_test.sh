#!/usr/bin/env bash
# shellcheck disable=SC2317
# shellcheck disable=SC2329

function test_normalize_test_function_name_empty() {
  assert_same "" "$(bashunit::helper::normalize_test_function_name)"
}

function test_normalize_test_function_name_one_word() {
  assert_same "Word" "$(bashunit::helper::normalize_test_function_name "word")"
}

function test_normalize_test_function_name_to_slot_writes_slot() {
  bashunit::helper::normalize_test_function_name_to_slot "test_some_logic"

  assert_same "Some logic" "$_BASHUNIT_HELPER_NORMALIZED_OUT"
}

function test_normalize_test_function_name_to_slot_does_not_shadow_internal_local() {
  # Regression: passing a value equal to the helper's own internal local name
  # ("result") must not corrupt the output (dynamic-scoping trap, see bash-style.md).
  local result="caller-owned"

  bashunit::helper::normalize_test_function_name_to_slot "result"

  assert_same "Result" "$_BASHUNIT_HELPER_NORMALIZED_OUT"
  assert_same "caller-owned" "$result"
}

function test_normalize_test_function_name_snake_case() {
  assert_same "Some logic" "$(bashunit::helper::normalize_test_function_name "test_some_logic")"
}

function test_normalize_double_test_function_name_snake_case() {
  assert_same "Test some logic" "$(bashunit::helper::normalize_test_function_name "test_test_some_logic")"
}

function test_normalize_test_function_name_camel_case() {
  assert_same "SomeLogic" "$(bashunit::helper::normalize_test_function_name "testSomeLogic")"
}

function test_normalize_test_function_name_custom_title() {
  bashunit::set_test_title "🔥 handles invalid input with 💣"
  local expected="🔥 handles invalid input with 💣"
  assert_same "$expected" \
    "$(bashunit::helper::normalize_test_function_name "test_handles_invalid_input")"
}

function test_normalize_test_function_name_uses_current_interpolated_name_from_state() {
  local fn_name="test_::1::_interpolated_output"
  local interpolated_fn="test_'value'_interpolated_output"

  bashunit::state::set_current_test_interpolated_function_name "$interpolated_fn"

  assert_same "'value' interpolated output" "$(bashunit::helper::normalize_test_function_name "$fn_name")"

  bashunit::state::reset_current_test_interpolated_function_name
}

function test_interpolate_fn_name() {
  local result
  result="$(bashunit::helper::interpolate_function_name "test_name_::1::_foo" "bar")"

  assert_same "test_name_'bar'_foo" "$result"
}

function test_interpolate_fn_name_without_placeholder_ignores_args() {
  local result
  result="$(bashunit::helper::interpolate_function_name "test_plain_name" "bar" "baz")"

  assert_same "test_plain_name" "$result"
}

function test_normalize_test_function_name_with_interpolation() {
  local fn="test_returns_value_::1::_and_::2::_given"
  # shellcheck disable=SC2155
  local interpolated_fn="$(bashunit::helper::interpolate_function_name "$fn" "3" "4")"

  assert_same "Returns value '3' and '4' given" \
    "$(bashunit::helper::normalize_test_function_name "$fn" "$interpolated_fn")"
}

function test_normalize_variable_name() {
  assert_same "valid_name123" "$(bashunit::helper::normalize_variable_name "valid_name123")"
  assert_same "non_valid_symbols__________" "$(bashunit::helper::normalize_variable_name "non_valid_symbols!@#$%^&*()")"
  assert_same "_123_starting_with_numbers" "$(bashunit::helper::normalize_variable_name "123_starting_with_numbers")"
  assert_same "variable_name_with_spaces" "$(bashunit::helper::normalize_variable_name "variable name with spaces")"
  assert_same "variable_name_with_hyphens" "$(bashunit::helper::normalize_variable_name "variable-name-with-hyphens")"
  assert_same "_123_variable_name_" \
    "$(bashunit::helper::normalize_variable_name "123 variable-name!")"
  assert_same "_" "$(bashunit::helper::normalize_variable_name "")"
  assert_same "variable_name_with_underscores" \
    "$(bashunit::helper::normalize_variable_name "variable_name_with_underscores")"
  assert_same "_variable" "$(bashunit::helper::normalize_variable_name "_variable")"
  # One for the letter, or one for each byte of it.
  assert_matches '^a__?o$' "$(bashunit::helper::normalize_variable_name "año")"
  assert_same "__________" "$(bashunit::helper::normalize_variable_name "!@#$%^&*()")"
}
