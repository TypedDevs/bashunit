#!/usr/bin/env bash
set -euo pipefail

function set_up() {
  _GLOBAL="aa-bb"
}

# @data_provider provide_multiples_values
function test_multiple_values_from_data_provider() {
  local first=$1
  local second=$2

  assert_equals "${_GLOBAL}" "$first-$second"
}

function provide_multiples_values() {
  echo "aa" "bb"
}

# @data_provider provide_single_values
function test_single_values_from_data_provider() {
  local data="$1"

  assert_not_equals "zero" "$data"
}

function provide_single_values() {
  echo "one"
  echo "two"
  echo "three"
}

# @data_provider provide_single_value
function test_single_value_from_data_provider() {
  local current_data="$1"

  assert_same "one" "$current_data"
}

function provide_single_value() {
  echo "one"
}

# @data_provider provide_empty_value
function test_empty_value_from_data_provider() {
  local first="$1"
  local second="$2"

  assert_same "" "$first"
  assert_same "two" "$second"
}

function provide_empty_value() {
  bashunit::data_set "" "two"
}

# @data_provider provide_long_value
function test_long_value_from_data_provider() {
  local value="$1"
  assert_same "abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyz" "$value"
}

function provide_long_value() {
  bashunit::data_set "abcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyzabcdefghijklmnopqrstuvwxyz"
}

# @data_provider provide_value_with_tabs
function test_value_with_tabs_from_data_provider() {
  local value="$1"

  assert_same "value	with	tabs" "$value"
}

function provide_value_with_tabs() {
  bashunit::data_set "value	with	tabs"
}

# @data_provider provide_value_with_newline
function test_value_with_newline_from_data_provider() {
  local value="$1"

  assert_same "value
with
newline" "$value"
}

function provide_value_with_newline() {
  bashunit::data_set "value
with
newline"
}

# @data_provider provide_value_with_whitespace
function test_value_with_whitespace_from_data_provider() {
  local first="$1"
  local second="$2"

  assert_same "first value" "$first"
  assert_same "second value" "$second"
}

function provide_value_with_whitespace() {
  bashunit::data_set "first value" "second value"
}

# @data_provider provide_value_with_trailing_whitespace
function test_trailing_whitespace_in_last_value_from_data_provider() {
  local expected="$1"
  local actual="$2"

  assert_same "${expected}" "${actual}"
}

function provide_value_with_trailing_whitespace() {
  # Each bashunit::data_set is passed the same value twice (expected, actual) to verify preservation
  bashunit::data_set "value " "value "
  bashunit::data_set "value    " "value    "
}

# @data_provider provide_eval_gotchas
function test_eval_gotchas_from_data_provider() {
  input=$1
  expected=$2
  assert_equals "${input}" "${expected}"
}

function provide_eval_gotchas() {
  echo "*" "*"
  echo "|" "|"
  echo "&" "&"
  echo ";" ";"
  echo "1;2" "1;2"
}

# @data_provider provide_single_arg_with_space
function test_single_arg_with_space_from_data_provider() {
  assert_same 1 $#
  assert_same "test     test" "$1"
}

function provide_single_arg_with_space() {
  bashunit::data_set "test     test"
}

# @data_provider provide_two_args_with_spaces
function test_two_args_with_spaces_from_data_provider() {
  assert_same 2 $#
  assert_same "first test" "$1"
  assert_same "second test" "$2"
}

function provide_two_args_with_spaces() {
  bashunit::data_set "first test" "second test"
}

function provide_trailing_backslash() {
  # shellcheck disable=SC1003  # a lone trailing backslash is the case under test
  echo 'C:\'
  echo 'plain'
}

# @data_provider provide_trailing_backslash
function test_a_value_ending_in_a_backslash_still_arrives() {
  assert_not_empty "${1-}"
}

function provide_lossless_values() {
  bashunit::data_set "" $'unit\037separator' $'line\none\n' $'trailing \t ' "C:\\path\\" '*;|&'
}

# @data_provider provide_lossless_values
function test_provider_values_arrive_without_record_delimiter_collisions() {
  assert_same 6 "$#"
  assert_same "" "$1"
  assert_same $'unit\037separator' "$2"
  assert_same $'line\none\n' "$3"
  assert_same $'trailing \t ' "$4"
  assert_same "C:\\path\\" "$5"
  assert_same '*;|&' "$6"
}

function provide_eval_assignment() {
  printf '%s\n' '${PROVIDER_EVAL_SIDE_EFFECT:=changed}'
}

# @data_provider provide_eval_assignment
function test_provider_eval_does_not_assign_in_runner() {
  assert_same changed "$1"
  assert_same unset "${PROVIDER_EVAL_SIDE_EFFECT-unset}"
}

function provide_echo_hash_and_parentheses() {
  echo 'color #fff'
  echo 'shape (round)'
  echo 'size 10'
}

# @data_provider provide_echo_hash_and_parentheses
function test_echo_provider_keeps_hash_and_parentheses_words() {
  assert_same 2 "$#"
  case "$1" in
  color) assert_same '#fff' "$2" ;;
  shape) assert_same '(round)' "$2" ;;
  size) assert_same 10 "$2" ;;
  esac
}

function provide_quoted_hash_and_parentheses() {
  bashunit::data_set hash $'first\v#fff'
  bashunit::data_set parentheses $'first\v(round)'
  bashunit::data_set hash_cr $'first\r#fff'
  bashunit::data_set parentheses_cr $'first\r(round)'
}

# @data_provider provide_quoted_hash_and_parentheses
function test_ansi_quoted_provider_values_keep_control_characters_next_to_metacharacters() {
  assert_same 2 "$#"
  case "$1" in
  hash) assert_same $'first\v#fff' "$2" ;;
  parentheses) assert_same $'first\v(round)' "$2" ;;
  hash_cr) assert_same $'first\r#fff' "$2" ;;
  parentheses_cr) assert_same $'first\r(round)' "$2" ;;
  esac
}

function provide_control_characters_with_signs_of_the_shell() {
  bashunit::data_set color $'\033[31mred\033[0m & blue' last
  bashunit::data_set all $'\a\b\f\v\r\t\n\'"\\ | ; *' last
}

# For a row with such a sign, bashunit reads the values itself.
# @data_provider provide_control_characters_with_signs_of_the_shell
function test_a_provider_value_keeps_control_characters_with_signs_of_the_shell() {
  case "$1" in
  color) assert_same $'\033[31mred\033[0m & blue' "$2" ;;
  all) assert_same $'\a\b\f\v\r\t\n\'"\\ | ; *' "$2" ;;
  esac
  assert_same last "$3"
}

function test_ansi_quoted_parser_values_keep_carriage_returns_next_to_metacharacters() {
  local hash_input="\$'first\\r#fff' ''"
  local parentheses_input="\$'first\\r(round)' ''"
  assert_same "Zmlyc3QNI2ZmZg==" "$(bashunit::runner::parse_data_provider_args "$hash_input")"
  assert_same "Zmlyc3QNKHJvdW5kKQ==" "$(bashunit::runner::parse_data_provider_args "$parentheses_input")"
}

# In Bash 5.0 to 5.2 with a UTF-8 locale, `read` takes what is behind the start of a letter
# for a part of it: the end of a value or of a row.
# @data_provider provide_values_with_a_byte_of_latin_1
function test_a_byte_that_is_not_utf_8_does_not_hide_the_next_value() {
  assert_same $'caf\351 two 3' "$1 $2 $#"
}

function provide_values_with_a_byte_of_latin_1() {
  bashunit::data_set $'caf\351' two $'a\303'
}

function test_a_byte_that_is_not_utf_8_does_not_hide_the_next_row() {
  local dir mode
  dir="$(bashunit::temp_dir)"
  printf '%s\n' '# @data_provider provide_rows' 'function test_row() { assert_same 1 "$#"; }' \
    "function provide_rows() { printf 'caf\\351\\n'; echo two; printf 'a\\303\\n'; }" >"$dir/a_test.sh"

  for mode in --no-parallel --parallel; do
    assert_contains "Tests:      3 passed, 3 total" "$(run_bashunit --no-color "$mode" "$dir/a_test.sh")"
  done
}

# @data_provider provide_tildes
function test_a_tilde_in_a_provider_value_is_not_the_home_folder() {
  assert_same '~|~/a|a=~/b|x:~|a~' "$1|$2|$3|$4|$5"
}

function provide_tildes() {
  # shellcheck disable=SC2088 # It has to stay as it is.
  bashunit::data_set '~' '~/a' 'a=~/b' 'x:~' 'a~'
}

# @data_provider provide_empty_values_at_the_end
function test_empty_values_at_the_end_arrive() {
  assert_same 3 "$#"
  assert_empty "$2$3"
}

function provide_empty_values_at_the_end() {
  bashunit::data_set a '' ''
  bashunit::data_set '' '' ''
  bashunit::data_set $'\n*' '' ''
  bashunit::data_set $'\t;' '' ''
}
