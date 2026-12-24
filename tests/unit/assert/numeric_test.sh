#!/usr/bin/env bash
# shellcheck disable=SC2327
# shellcheck disable=SC2328
# shellcheck disable=SC2329

function test_successful_assert_exit_code() {
  function fake_function() {
    exit 0
  }

  assert_empty "$(assert_exit_code "0" "$(fake_function)")"
}

function test_unsuccessful_assert_exit_code() {
  function fake_function() {
    exit 1
  }

  assert_same "$(bashunit::console_results::print_failed_test "Unsuccessful assert exit code" "1" "to be" "0")" \
    "$(assert_exit_code "0" "$(fake_function)")"
}

function test_successful_return_assert_exit_code() {
  function fake_function() {
    return 0
  }

  fake_function

  assert_exit_code "0"
}

function test_unsuccessful_return_assert_exit_code() {
  function fake_function() {
    return 1
  }

  assert_exit_code "1" "$(fake_function)"
}

# `[ -eq ]`/`[ -ne ]` exit with status 2 (not 1) when an operand is not an
# integer. The exit-code assertions must read that as "did not match" and fail;
# reading it as "matched" would count a bogus assertion as passed.
function test_assert_exit_code_fails_when_the_expected_code_is_not_an_integer() {
  assert_same "$(bashunit::console_results::print_failed_test \
    "Assert exit code fails when the expected code is not an integer" "0" "to be" "not-a-number")" \
    "$(assert_exit_code "not-a-number" "" "0" 2>/dev/null)"
}

function test_assert_exit_code_fails_when_the_actual_code_is_not_an_integer() {
  assert_same "$(bashunit::console_results::print_failed_test \
    "Assert exit code fails when the actual code is not an integer" "not-a-number" "to be" "0")" \
    "$(assert_exit_code "0" "" "not-a-number" 2>/dev/null)"
}

function test_assert_unsuccessful_code_fails_when_the_actual_code_is_not_an_integer() {
  assert_same "$(bashunit::console_results::print_failed_test \
    "Assert unsuccessful code fails when the actual code is not an integer" \
    "not-a-number" "to be non-zero")" \
    "$(assert_unsuccessful_code "" "" "not-a-number" 2>/dev/null)"
}

function test_assert_successful_code_fails_when_the_actual_code_is_not_an_integer() {
  assert_same "$(bashunit::console_results::print_failed_test \
    "Assert successful code fails when the actual code is not an integer" \
    "not-a-number" "to be exactly" "0")" \
    "$(assert_successful_code "" "" "not-a-number" 2>/dev/null)"
}

function test_successful_assert_successful_code() {
  function fake_function() {
    return 0
  }

  assert_empty "$(assert_successful_code "$(fake_function)")"
}

function test_unsuccessful_assert_successful_code() {
  function fake_function() {
    return 2
  }

  assert_same \
    "$(bashunit::console_results::print_failed_test "Unsuccessful assert successful code" "2" "to be exactly" "0")" \
    "$(assert_successful_code "$(fake_function)")"
}

function test_successful_assert_unsuccessful_code() {
  function fake_function() {
    return 2
  }

  assert_empty "$(assert_unsuccessful_code "$(fake_function)")"
}

function test_unsuccessful_assert_unsuccessful_code() {
  function fake_function() {
    return 0
  }

  assert_same "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert unsuccessful code" "0" "to be non-zero")" \
    "$(assert_unsuccessful_code "$(fake_function)")"
}

function test_successful_assert_less_than() {
  assert_empty "$(assert_less_than "3" "1")"
}

function test_unsuccessful_assert_less_than() {
  assert_same \
    "$(bashunit::console_results::print_failed_test "Unsuccessful assert less than" "3" "to be less than" "1")" \
    "$(assert_less_than "1" "3")"
}

function test_successful_assert_less_or_equal_than_with_a_smaller_number() {
  assert_empty "$(assert_less_or_equal_than "3" "1")"
}

function test_successful_assert_less_or_equal_than_with_an_equal_number() {
  assert_empty "$(assert_less_or_equal_than "3" "3")"
}

function test_unsuccessful_assert_less_or_equal_than() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert less or equal than" "3" "to be less than or equal to" "1")" \
    "$(assert_less_or_equal_than "1" "3")"
}

function test_successful_assert_greater_than() {
  assert_empty "$(assert_greater_than "1" "3")"
}

function test_unsuccessful_assert_greater_than() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert greater than" "1" "to be greater than" "3")" \
    "$(assert_greater_than "3" "1")"
}

function test_successful_assert_greater_or_equal_than_with_a_smaller_number() {
  assert_empty "$(assert_greater_or_equal_than "1" "3")"
}

function test_successful_assert_greater_or_equal_than_with_an_equal_number() {
  assert_empty "$(assert_greater_or_equal_than "3" "3")"
}

function test_unsuccessful_assert_greater_or_equal_than() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert greater or equal than" "1" "to be greater than or equal to" "3")" \
    "$(assert_greater_or_equal_than "3" "1")"
}

function test_assert_between_accepts_values_inside_inclusive_integer_bounds() {
  assert_between "1" "10" "5"
  assert_between "1" "10" "1"
  assert_between "1" "10" "10"
}

function test_assert_between_supports_decimals_and_negative_numbers() {
  assert_between "0.1" "0.3" "0.2"
  assert_between "-10.5" "-1.5" "-3.25"
  assert_between "+1" "+10" "+5"
}

function test_assert_between_reports_the_violated_lower_bound() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Assert between reports the violated lower bound" "0" "to be between" "1 and 10" "Violated lower bound" "1")" \
    "$(assert_between "1" "10" "0")"
}

function test_assert_between_reports_the_violated_upper_bound() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Assert between reports the violated upper bound" "11" "to be between" "1 and 10" "Violated upper bound" "10")" \
    "$(assert_between "1" "10" "11")"
}

function test_range_assertions_count_as_exactly_one_assertion() {
  local before=$_BASHUNIT_ASSERTIONS_PASSED
  assert_between "1" "10" "5"
  local after=$_BASHUNIT_ASSERTIONS_PASSED

  assert_same 1 "$((after - before))"

  before=$_BASHUNIT_ASSERTIONS_PASSED
  assert_not_between "1" "10" "11"
  after=$_BASHUNIT_ASSERTIONS_PASSED

  assert_same 1 "$((after - before))"
}

function test_assert_not_between_is_the_exact_negation() {
  assert_not_between "1" "10" "0"
  assert_not_between "1" "10" "11"
  assert_assertion_fails assert_not_between "1" "10" "1"
  assert_assertion_fails assert_not_between "1" "10" "5"
  assert_assertion_fails assert_not_between "1" "10" "10"
}

# @data_provider provide_invalid_range_assertion_inputs
function test_range_assertions_reject_invalid_inputs_as_usage_errors() {
  local assertion=$1
  local min=$2
  local max=$3
  local actual=$4
  local expected_detail=$5
  local output exit_code=0

  output=$("$assertion" "$min" "$max" "$actual" 2>&1) || exit_code=$?

  assert_same 2 "$exit_code"
  assert_same "bashunit: assertion usage error: $assertion $expected_detail" "$output"
}

# Operands wider than the fork-free fixed-point path fall through to bc, which
# cannot parse the leading `+` that the assertions otherwise accept.
function test_range_assertions_accept_a_leading_plus_on_wide_operands() {
  assert_empty "$(assert_between "+1" "+9999999999999999999999" "+5" 2>&1)"
  assert_empty "$(assert_not_between "+1" "+10" "+9999999999999999999999" 2>&1)"
}

function provide_invalid_range_assertion_inputs() {
  bashunit::data_set assert_between abc 10 5 \
    "expects numeric min, max, and actual values, got 'abc', '10', '5'"
  bashunit::data_set assert_between 1 1.2.3 1 \
    "expects numeric min, max, and actual values, got '1', '1.2.3', '1'"
  bashunit::data_set assert_not_between 1 10 nope \
    "expects numeric min, max, and actual values, got '1', '10', 'nope'"
  bashunit::data_set assert_between 10 1 5 "expects min <= max, got '10' and '1'"
  bashunit::data_set assert_not_between 10 1 5 "expects min <= max, got '10' and '1'"
}

function test_successful_assert_within_delta() {
  assert_empty "$(assert_within_delta "3.14159" "3.14" "0.01")"
}

function test_successful_assert_within_delta_with_a_negative_difference() {
  assert_empty "$(assert_within_delta "100" "105" "10")"
}

function test_successful_assert_within_delta_when_equal() {
  assert_empty "$(assert_within_delta "42" "42" "0")"
}

function test_unsuccessful_assert_within_delta() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert within delta" "105" "to be within 3 of" "100")" \
    "$(assert_within_delta "100" "105" "3")"
}

function test_unsuccessful_assert_within_delta_with_a_non_numeric_value() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert within delta with a non numeric value" \
    "abc 105 3" "to all be numeric")" \
    "$(assert_within_delta "abc" "105" "3")"
}

# A second dot and an inner sign both reached bc before: the first leaked a raw
# `Parse error` into the report, the second silently evaluated `5-3` as 2.
function test_assert_within_delta_rejects_a_second_decimal_point() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Assert within delta rejects a second decimal point" \
    "1.2.3 1 0.5" "to all be numeric")" \
    "$(assert_within_delta "1.2.3" "1" "0.5" 2>&1)"
}

function test_assert_within_delta_rejects_an_inner_sign() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Assert within delta rejects an inner sign" \
    "5-3 1 0.5" "to all be numeric")" \
    "$(assert_within_delta "5-3" "1" "0.5" 2>&1)"
}

# bc cannot parse a leading `+`, but bashunit::assert::_is_numeric accepts one,
# so this pair used to reach the comparison, get an empty result back, and fail
# the assertion. The fixed-point path handles the sign itself.
function test_assert_within_delta_accepts_a_leading_plus() {
  assert_within_delta "+5" "5" "1"
  assert_within_delta "5" "+5" "1"
}

# The fixed-point path deliberately refuses operands it cannot represent exactly
# in 64-bit integer arithmetic and hands them to the bc/awk chain. This one has
# more digits than that path allows, so it exercises the fallback rather than
# the fast path -- and must still give the same answer.
function test_assert_within_delta_falls_back_for_very_high_precision() {
  assert_within_delta "1.00000000000000000001" "1.00000000000000000002" "0.1"
}

function test_assert_within_delta_compares_mixed_precision_operands() {
  assert_within_delta "100" "100.0001" "0.001"
  assert_within_delta "1.000" "1" "0"
  assert_within_delta "3.14159" "3.1416" "0.0001"
}

function test_assert_within_delta_handles_negative_operands() {
  assert_within_delta "-2.5" "-2.4" "0.2"
}

function test_comparisons_accept_decimals() {
  assert_empty "$(assert_greater_than "1.5" "2.5" 2>&1)"
  assert_empty "$(assert_less_than "2.5" "1.5" 2>&1)"
  assert_empty "$(assert_greater_or_equal_than "2.50" "2.5" 2>&1)"
  assert_empty "$(assert_less_or_equal_than "-0.5" "-1" 2>&1)"
  assert_assertion_fails assert_greater_than "2.5" "1.5"
  assert_assertion_fails assert_less_than "1.5" "2.5"
}

function test_comparisons_keep_negative_and_zero_padded_integers() {
  assert_empty "$(assert_less_than "0" "-5" 2>&1)"
  assert_empty "$(assert_greater_than "-10" "-5" 2>&1)"
  assert_empty "$(assert_greater_than "7" "08" 2>&1)"
  assert_empty "$(assert_less_than "09" "8" 2>&1)"
}

function provide_invalid_comparison_inputs() {
  bashunit::data_set assert_greater_than 1 abc "expects numeric expected and actual values, got '1', 'abc'"
  bashunit::data_set assert_greater_than "" "" "expects numeric expected and actual values, got '', ''"
  bashunit::data_set assert_less_than x 1 "expects numeric expected and actual values, got 'x', '1'"
  bashunit::data_set assert_less_or_equal_than 1 1.2.3 "expects numeric expected and actual values, got '1', '1.2.3'"
  bashunit::data_set assert_greater_or_equal_than 1 "" "expects numeric expected and actual values, got '1', ''"
}

# @data_provider provide_invalid_comparison_inputs
function test_comparisons_reject_non_numeric_input_as_usage_errors() {
  local assertion=$1
  local expected=$2
  local actual=$3
  local expected_detail=$4
  local output exit_code=0

  output=$("$assertion" "$expected" "$actual" 2>&1) || exit_code=$?

  assert_same 2 "$exit_code"
  assert_same "bashunit: assertion usage error: $assertion $expected_detail" "$output"
}

function provide_invalid_count_inputs() {
  bashunit::data_set assert_array_length abc "expects a whole number for the expected length, got 'abc'"
  bashunit::data_set assert_array_length -1 "expects a whole number for the expected length, got '-1'"
  bashunit::data_set assert_line_count abc "expects a whole number for the expected count, got 'abc'"
  bashunit::data_set assert_line_count 1.5 "expects a whole number for the expected count, got '1.5'"
}

# @data_provider provide_invalid_count_inputs
function test_count_assertions_reject_a_non_numeric_expected_value() {
  local assertion=$1
  local expected=$2
  local expected_detail=$3
  local output exit_code=0

  output=$("$assertion" "$expected" "a" 2>&1) || exit_code=$?

  assert_same 2 "$exit_code"
  assert_same "bashunit: assertion usage error: $assertion $expected_detail" "$output"
}

function test_comparisons_accept_whitespace_padded_numbers() {
  assert_empty "$(assert_less_than 100 "      45" 2>&1)"
  assert_empty "$(assert_greater_than " 40" $'94\n' 2>&1)"
  assert_empty "$(assert_array_length " 2" a b 2>&1)"
  assert_empty "$(assert_line_count "  1" "a" 2>&1)"
}

function test_comparisons_handle_integers_wider_than_64_bits() {
  assert_empty "$(assert_greater_than 1 99999999999999999999 2>&1)"
  assert_empty "$(assert_less_than 99999999999999999999 1 2>&1)"
  assert_empty "$(assert_greater_or_equal_than 9223372036854775808 9223372036854775808 2>&1)"
  assert_assertion_fails assert_greater_than 99999999999999999999 1
}

function test_count_assertions_accept_a_zero_padded_expected_value() {
  assert_empty "$(assert_array_length 02 a b 2>&1)"
  assert_empty "$(assert_line_count 02 $'a\nb' 2>&1)"
}

function test_array_length_does_not_wrap_a_large_expected_value() {
  assert_assertion_fails assert_array_length 18446744073709551618 a b
}

function test_line_count_does_not_wrap_a_large_expected_value() {
  assert_assertion_fails assert_line_count 18446744073709551618 $'a\nb'
}

function test_comparisons_keep_large_integer_precision_without_bc() {
  bashunit::mock bashunit::dependencies::has_bc false
  assert_empty "$(assert_greater_than 9007199254740992000 9007199254740992001 2>&1)"
  assert_empty "$(assert_less_than 9007199254740992001 9007199254740992000 2>&1)"
  assert_assertion_fails assert_less_or_equal_than 9007199254740992000 9007199254740992001
  assert_assertion_fails assert_greater_or_equal_than 9007199254740992001 9007199254740992000
  assert_empty "$(assert_greater_than -9007199254740992001 -9007199254740992000 2>&1)"
  assert_empty "$(assert_less_than -9007199254740992000 -9007199254740992001 2>&1)"
}

# @data_provider provide_long_numbers_with_a_delta
function test_assert_within_delta_knows_all_digits_of_a_long_number() {
  bashunit::mock bashunit::dependencies::has_bc false

  assert_assertion_passes assert_within_delta "$1" "$2" "$3"
  assert_assertion_passes assert_within_delta "$2" "$1" "$3"
  assert_assertion_fails assert_within_delta "$1" "$2" "$4"
  assert_assertion_fails assert_within_delta "$2" "$1" "$4"
}

function provide_long_numbers_with_a_delta() {
  bashunit::data_set 1720705883457000000 1720705883457000005 5 4
  bashunit::data_set 1720705883457000000.5 1720705883457000001 0.5 0.4
  bashunit::data_set -612800073666140948.000000001 -612800073666140949.000000001 1 0.9
  bashunit::data_set 999999999999999999999 1000000000000000000000 1 0
  bashunit::data_set 0001720705883457000000.25 +1720705883457000000.5 .25 0.2
  bashunit::data_set -1720705883457000000.5 0.5 1720705883457000001 1720705883457000000.9
  bashunit::data_set 999999999999999999999.5 1000000000000000000000 +0.5 -1
}
