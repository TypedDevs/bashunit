#!/usr/bin/env bash

# These operands are too wide for 64-bit integer arithmetic.
function test_is_le_handles_a_leading_plus_on_operands_wider_than_the_fixed_point_path() {
  local stderr exit_code=0
  stderr=$(bashunit::math::is_le "+1" "+9999999999999999999999" 2>&1) || exit_code=$?

  assert_same 0 "$exit_code"
  assert_empty "$stderr"
}

function test_is_le_rejects_a_greater_left_operand_with_a_leading_plus() {
  local stderr exit_code=0
  stderr=$(bashunit::math::is_le "+9999999999999999999999" "+1" 2>&1) || exit_code=$?

  assert_same 1 "$exit_code"
  assert_empty "$stderr"
}

# Neither the shell nor awk knows all digits of such a number.
# @data_provider provide_long_numbers
function test_is_le_compares_all_digits_of_a_long_number() {
  assert_successful_code "$(bashunit::math::is_le "$1" "$2")"
  assert_unsuccessful_code "$(bashunit::math::is_le "$2" "$1")"
}

function provide_long_numbers() {
  bashunit::data_set 1720705883457000000 1720705883457000001
  bashunit::data_set 425190238492030479650439 425190238492030479650440
  bashunit::data_set 698098146493816698.000000001 698098146493816698.000000101
  bashunit::data_set -89102286652625677875996.15 -89102286652625677875996.05
  bashunit::data_set -89102286652625677875996 +0.5
  bashunit::data_set 9 0010000000000000000000000
  bashunit::data_set 32352812963139575.5 32352812963139575.50000001
}

function test_is_le_takes_a_long_number_for_equal_to_itself() {
  assert_successful_code "$(bashunit::math::is_le 1720705883457000001.50 +01720705883457000001.5)"
  assert_successful_code "$(bashunit::math::is_le 0 -0.00000000000000000000)"
  assert_successful_code "$(bashunit::math::is_le -0.00000000000000000000 0)"
}

# @data_provider provide_sums
function test_sum_of_numbers_of_any_length() {
  bashunit::math::sum_to_slot "$1" "$2"

  assert_matches "^0*$3$" "$_BASHUNIT_MATH_SUM_OUT"
}

function provide_sums() {
  bashunit::data_set 0 0 0
  bashunit::data_set 08 09 17
  bashunit::data_set 99999999999999999 1 100000000000000000
  bashunit::data_set 5 99999999999999999999999999999999999 100000000000000000000000000000000004
  bashunit::data_set 100000000000000000000000000000000000 100000000000000000 100000000000000000100000000000000000
}

function test_shuffle_is_deterministic_for_a_given_seed() {
  local first second
  first=$(printf '%s\n' a b c d e f g h | bashunit::math::shuffle 12345)
  second=$(printf '%s\n' a b c d e f g h | bashunit::math::shuffle 12345)

  assert_equals "$first" "$second"
}

function test_shuffle_differs_for_different_seeds() {
  local one two
  one=$(printf '%s\n' a b c d e f g h | bashunit::math::shuffle 1)
  two=$(printf '%s\n' a b c d e f g h | bashunit::math::shuffle 2)

  assert_not_equals "$one" "$two"
}

function test_shuffle_preserves_all_items() {
  local shuffled_sorted input_sorted
  shuffled_sorted=$(printf '%s\n' a b c d e f g h | bashunit::math::shuffle 7 | sort)
  input_sorted=$(printf '%s\n' a b c d e f g h | sort)

  assert_equals "$input_sorted" "$shuffled_sorted"
}

function test_shuffle_actually_reorders_for_a_known_seed() {
  local original shuffled
  original=$(printf '%s\n' a b c d e f g h)
  shuffled=$(printf '%s\n' a b c d e f g h | bashunit::math::shuffle 12345)

  assert_not_equals "$original" "$shuffled"
}
