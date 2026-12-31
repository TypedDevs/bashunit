#!/usr/bin/env bash

# shellcheck disable=SC2155

function test_calculate_integer_addition() {
  local result
  result=$(bashunit::math::calculate "2 + 3")

  assert_equals "5" "$result"
}

function test_calculate_integer_subtraction() {
  local result
  result=$(bashunit::math::calculate "10 - 4")

  assert_equals "6" "$result"
}

function test_calculate_integer_multiplication() {
  local result
  result=$(bashunit::math::calculate "3 * 7")

  assert_equals "21" "$result"
}

function test_calculate_integer_division() {
  local result
  result=$(bashunit::math::calculate "10 / 2")

  assert_equals "5" "$result"
}

function test_calculate_zero_result() {
  local result
  result=$(bashunit::math::calculate "0 + 0")

  assert_equals "0" "$result"
}

function test_calculate_with_bc_for_decimal() {
  bashunit::skip_unless_command bc

  local result
  result=$(bashunit::math::calculate "1.5 + 2.5")

  assert_equals "4.0" "$result"
}

function test_calculate_fallback_to_awk_for_decimal() {
  bashunit::skip_unless_command awk

  bashunit::mock bashunit::dependencies::has_bc false

  local result
  result=$(bashunit::math::calculate "1.5 + 2.5")

  assert_equals "4" "$result"
}

function test_calculate_fallback_to_bash_arithmetic_for_decimal() {
  bashunit::mock bashunit::dependencies::has_bc false
  bashunit::mock bashunit::dependencies::has_awk false

  local result
  result=$(bashunit::math::calculate "10.5 + 20.3")

  assert_equals "30" "$result"
}

# The fixed-point path refuses operands too wide for 64-bit integer arithmetic
# and hands them to bc, which cannot parse a leading `+` and answers with a parse
# error on stderr and an empty result -- read as "greater than" by the caller.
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

# Neither the shell nor awk knows all digits of such a number, and bc is often missing.
# @data_provider provide_long_numbers
function test_is_le_compares_all_digits_of_a_long_number() {
  bashunit::mock bashunit::dependencies::has_bc false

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
  bashunit::mock bashunit::dependencies::has_bc false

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

# @data_provider provide_counts
function test_count_has_no_leading_zeros() {
  bashunit::math::count_to_slot "$1"

  assert_same "$2" "$_BASHUNIT_MATH_COUNT_OUT"
}

function provide_counts() {
  bashunit::data_set 0 0
  bashunit::data_set 000 0
  bashunit::data_set 08 8
  bashunit::data_set 012 12
  bashunit::data_set 100 100
  bashunit::data_set 999999999 999999999
  bashunit::data_set 00000000000000000000000000012 12
}

# @data_provider provide_no_counts
function test_no_count() {
  local status=0
  bashunit::math::count_to_slot "$1" "${2:-}" || status=$?

  assert_same 1 "$status"
}

function provide_no_counts() {
  bashunit::data_set ""
  bashunit::data_set abc
  bashunit::data_set -1
  bashunit::data_set 1.5
  bashunit::data_set " 1"
  bashunit::data_set 1000000000
  bashunit::data_set 99999999999999999999
  bashunit::data_set 9223372036854775808 9223372036854775807
  bashunit::data_set 9999999999999999999 9223372036854775807
}

function test_count_up_to_another_maximum() {
  bashunit::math::count_to_slot 1798709812123456789 9223372036854775807

  assert_same 1798709812123456789 "$_BASHUNIT_MATH_COUNT_OUT"
}

# @data_provider provide_decimals_without_a_sign
function test_decimal_without_a_sign() {
  local status=0
  bashunit::math::is_unsigned_decimal "$1" || status=$?

  assert_same "$2" "$status"
}

function provide_decimals_without_a_sign() {
  bashunit::data_set 10 0
  bashunit::data_set 1.5 0
  bashunit::data_set .5 0
  bashunit::data_set 5. 0
  bashunit::data_set "" 1
  bashunit::data_set . 1
  bashunit::data_set 9.9.9 1
  bashunit::data_set abc 1
  bashunit::data_set -1 1
}
