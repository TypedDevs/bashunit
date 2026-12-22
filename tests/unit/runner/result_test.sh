#!/usr/bin/env bash

# --- get_failure_source_context ----------------------------------------------
# The Source: block exists to point at the assertion that failed inside the
# failing test. A one-line test closes on its own definition line, so the walk
# must take the body from there instead of running into the next function.

function test_failure_source_context_stays_inside_a_one_line_test() {
  local file
  file="$(bashunit::temp_file ctx)"
  printf 'function test_one() { assert_same 1 2; }\nfunction test_two() {\n  assert_same 3 3\n}\n' >"$file"

  local out
  out="$(bashunit::runner::get_failure_source_context "$file" 1)"

  assert_not_contains "assert_same 3 3" "$out"
  assert_contains "assert_same 1 2" "$out"
}

function test_failure_source_context_omits_a_one_line_test_without_asserts() {
  local file
  file="$(bashunit::temp_file ctx)"
  printf 'function test_one() { echo hi; }\nfunction test_two() {\n  assert_same 3 3\n}\n' >"$file"

  local out
  out="$(bashunit::runner::get_failure_source_context "$file" 1)"

  assert_not_contains "assert_same 3 3" "$out"
  assert_empty "$out"
}

function test_failure_source_context_keeps_a_multi_line_test() {
  local file
  file="$(bashunit::temp_file ctx)"
  printf 'function test_one() {\n  assert_same 1 2\n}\nfunction test_two() {\n  assert_same 3 3\n}\n' >"$file"

  local out
  out="$(bashunit::runner::get_failure_source_context "$file" 1)"

  assert_contains "assert_same 1 2" "$out"
  assert_not_contains "assert_same 3 3" "$out"
}

function test_failure_source_context_drops_the_one_line_separator() {
  local file
  file="$(bashunit::temp_file ctx)"
  printf 'function test_one() { assert_same 1 2; }\n' >"$file"

  local out
  out="$(bashunit::runner::get_failure_source_context "$file" 1)"

  assert_contains "assert_same 1 2" "$out"
  assert_not_contains "assert_same 1 2;" "$out"
}

# A test of seven lines, with an assertion on the lines 2, 3, 5, 6 and 7.
function _long_test() {
  local file
  file="$(bashunit::temp_file ctx)"
  {
    echo 'function test_one() {'
    printf '  assert_same %s\n' "1 1" "2 2"
    echo '  check_server'
    printf '  assert_same %s\n' "3 3" "4 4" "5 5"
    echo '}'
  } >"$file"
  printf '%s\n' "$file"
}

# @data_provider provide_failing_lines
function test_failure_source_context_marks_the_line_that_failed() {
  local file _BASHUNIT_COLOR_FAINT=""
  file="$(_long_test)"

  assert_same "$2" "$(bashunit::runner::get_failure_source_context "$file" 1 "${1//FILE/$file}" |
    strip_ansi | sed 's/^    \([0-9]\)/  \1/; s/: .*//' | grep '[0-9]' | tr '\n' ' ')"
}

function provide_failing_lines() {
  # Two assertions before and behind it are enough.
  bashunit::data_set $'Expected\n    at FILE:2' "  > 2   3   5 "
  bashunit::data_set $'    at FILE:5\n    in helper at x.sh:9' "  2   3   > 5   6   7 "
  bashunit::data_set '    at FILE:7' "  5   6   > 7 "
  # The line can call a function with the assertion.
  bashunit::data_set '    at FILE:4' "  2   3   > 4   5   6 "
  # Several can fail, and none can be known.
  bashunit::data_set $'    at FILE:2\n    at FILE:7' "  > 2   3   5   6   > 7 "
  bashunit::data_set '    Expected' "  2   3   5   6   7 "
  bashunit::data_set '    at other.sh:5' "  2   3   5   6   7 "
  # The value of a failure can look like a line.
  bashunit::data_set $'      at FILE:6\n    at FILE:2' "  > 2   3   5 "
}

# @data_provider provide_lines_behind_a_brace
function test_failure_source_context_goes_on_behind_a_brace_inside_the_test() {
  local file _BASHUNIT_COLOR_FAINT=$'\033[2m'
  file="$(bashunit::temp_file ctx)"
  printf '%s\n' '  function test_one() {' '    {' '      assert_same 1 1' '    }' '    assert_same 2 2' \
    '    cat <<X' '}' 'X' '    assert_same 3 3' '  }' 'function helper() {' '  assert_same 4 4' '}' >"$file"

  assert_same "$2" "$(bashunit::runner::get_failure_source_context "$file" 1 "${1//FILE/$file}" |
    strip_ansi | sed 's/: .*//' | grep '[0-9]' | tr -d '\n')"
}

function provide_lines_behind_a_brace() {
  bashunit::data_set $'    \033[2mat FILE:5\033[0m' "    3  > 5"
  bashunit::data_set $'    \033[2mat FILE:9\033[0m' "    3    5  > 9"
  bashunit::data_set $'    \033[2mat FILE:9\033[0m\n    \033[2min helper at FILE:12\033[0m' "    3    5  > 9"
  bashunit::data_set '    Expected' "    3    5"
}

function test_failure_source_context_keeps_a_multi_line_test_whose_definition_ends_in_an_expansion() {
  local file
  file="$(bashunit::temp_file ctx)"
  printf 'function test_one() { local v=${HOME}\n  assert_same 1 2\n}\n' >"$file"

  local out
  out="$(bashunit::runner::get_failure_source_context "$file" 1)"

  assert_contains "assert_same 1 2" "$out"
}
