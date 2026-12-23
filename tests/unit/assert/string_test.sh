#!/usr/bin/env bash
# shellcheck disable=SC2327
# shellcheck disable=SC2328
# shellcheck disable=SC2329

function test_successful_assert_not_equals() {
  assert_empty "$(assert_not_equals "1" "2")"
}

function test_unsuccessful_assert_not_equals() {
  assert_same "$(bashunit::console_results::print_failed_test "Unsuccessful assert not equals" "1" "to not be" "1")" \
    "$(assert_not_equals "1" "1")"
}

function test_unsuccessful_assert_not_equals_with_special_chars() {
  local str1="${_BASHUNIT_COLOR_FAILED}✗ Failed${_BASHUNIT_COLOR_DEFAULT} foo"
  local str2="✗ Failed foo"

  assert_equals "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert not equals with special chars" \
    "$str1" "to not be" "$str2")" \
    "$(assert_not_equals "$str1" "$str2")"
}

function test_successful_assert_equals() {
  assert_equals "✗ Failed foo" \
    "${_BASHUNIT_COLOR_FAILED}✗ Failed${_BASHUNIT_COLOR_DEFAULT} foo"
}

function test_successful_assert_equals_with_special_chars() {
  # Two independently-colored strings, not the same variable twice: both
  # sides must have their ANSI codes stripped for this to pass, so a broken
  # strip on either side would surface here.
  local str1="${_BASHUNIT_COLOR_FAILED}✗ Failed${_BASHUNIT_COLOR_DEFAULT} foo"
  local str2="${_BASHUNIT_COLOR_PASSED}✗ Failed${_BASHUNIT_COLOR_DEFAULT} foo"

  assert_equals "$str1" "$str2"
}

function test_unsuccessful_assert_equals() {
  local str1="${_BASHUNIT_COLOR_FAILED}✗ Failed${_BASHUNIT_COLOR_DEFAULT} str1"
  local str2="${_BASHUNIT_COLOR_FAILED}✗ Failed${_BASHUNIT_COLOR_DEFAULT} str2"

  assert_same "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert equals" \
    "✗ Failed str1" \
    "but got " \
    "✗ Failed str2")" \
    "$(assert_equals "$str1" "$str2")"
}

function test_successful_assert_contains_ignore_case() {
  assert_empty "$(assert_contains_ignore_case "Linux" "GNU/LINUX")"
}

# ASCII case folding is the whole of what this assertion promises, and it has
# two implementations -- nocasematch from Bash 3.1, two `tr` pipelines below
# that. This runs on both: the Bash 3.0 job takes the `tr` branch, every other
# job the fast one. Non-ASCII is deliberately not asserted, because BSD `tr`
# folds it, GNU and busybox `tr` do not, and nocasematch itself only folds it
# in a UTF-8 locale (#1351).
function test_assert_contains_ignore_case_folds_ascii_on_either_implementation() {
  assert_empty "$(assert_contains_ignore_case "linux" "GNU/LINUX")"
  assert_empty "$(assert_contains_ignore_case "LINUX" "gnu/linux")"
  assert_empty "$(assert_contains_ignore_case "LiNuX" "GnU/lInUx")"
  assert_empty "$(assert_contains_ignore_case "0-9_." "0-9_.")"
}

function test_unsuccessful_assert_contains_ignore_case() {
  assert_same "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert contains ignore case" "GNU/LINUX" "to contain" "Unix")" \
    "$(assert_contains_ignore_case "Unix" "GNU/LINUX")"
}

function test_successful_assert_contains() {
  assert_empty "$(assert_contains "Linux" "GNU/Linux")"
}

function test_unsuccessful_assert_contains() {
  assert_same \
    "$(bashunit::console_results::print_failed_test "Unsuccessful assert contains" "GNU/Linux" "to contain" "Unix")" \
    "$(assert_contains "Unix" "GNU/Linux")"
}

function test_successful_assert_not_contains() {
  assert_empty "$(assert_not_contains "Linus" "GNU/Linux")"
}

function test_unsuccessful_assert_not_contains() {
  assert_same "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert not contains" "GNU/Linux" "to not contain" "Linux")" \
    "$(assert_not_contains "Linux" "GNU/Linux")"
}

function test_successful_assert_matches() {
  assert_empty "$(assert_matches ".*Linu*" "GNU/Linux")"
}

function test_successful_assert_matches_with_leading_dash_pattern() {
  assert_empty "$(assert_matches "-[0-9]+" "-5" 2>&1)"
  assert_empty "$(assert_matches "-5 -6" $'-5\n-6' 2>&1)"
}

function test_unsuccessful_assert_matches_with_leading_dash_pattern() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Unsuccessful assert matches with leading dash pattern" "bar" "to match" "-x")" \
    "$(assert_matches "-x" "bar" 2>&1)"
}

function test_unsuccessful_assert_not_matches_with_leading_dash_pattern() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Unsuccessful assert not matches with leading dash pattern" "-5" "to not match" "-5")" \
    "$(assert_not_matches "-5" "-5" 2>&1)"
}

function test_regex_assertions_fail_when_the_pattern_is_invalid() {
  local assertion relation
  for assertion in assert_matches assert_not_matches; do
    relation="to match"
    if [ "$assertion" = assert_not_matches ]; then
      relation="to not match"
    fi
    assert_same \
      "$(bashunit::console_results::print_failed_test \
        "Regex assertions fail when the pattern is invalid" "text" "$relation" '[')" "$("$assertion" '[' text 2>&1)"
  done
}

function test_invalid_regex_count_fails_without_pipe_diagnostics() {
  local input=0123456789abcdef index
  for ((index = 0; index < 14; index++)); do
    input="$input$input"
  done
  local diagnostics status=0
  diagnostics="$(bashunit::assert::_grep_count_to_slot '[' "$input" 2>&1)" || status=$?
  assert_same 1 "$status"
  assert_empty "$diagnostics"
}

function test_successful_assert_not_matches_with_leading_dash_pattern() {
  assert_empty "$(assert_not_matches "-x" "bar" 2>&1)"
}

function test_unsuccessful_assert_not_matches_with_cross_line_leading_dash_pattern() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Unsuccessful assert not matches with cross line leading dash pattern" $'-5\n-6' "to not match" "-5 -6")" \
    "$(assert_not_matches "-5 -6" $'-5\n-6' 2>&1)"
}

# For grep, a pattern with two lines is two patterns, so one of them was enough.
function test_a_pattern_with_several_lines_matches_as_a_whole() {
  assert_matches $'^one\nt.o$' $'one\ntwo'
  assert_not_matches $'one\nthree' $'one\ntwo'
  assert_assertion_fails_with "to match" assert_matches $'one\nthree' $'one\ntwo'
  assert_assertion_fails_with "to match" assert_matches $'three\n' "one"
  assert_assertion_fails_with "to not match" assert_not_matches $'one\ntwo' $'one\ntwo'
}

function test_each_line_of_a_pattern_can_have_anchors() {
  assert_matches $'^one$\n^two$' $'one\ntwo'
  assert_matches $'one$\ntwo' $'zero one\ntwo'
  assert_matches $'^two$\n^three$' $'one\ntwo\nthree\nfour'
  assert_matches $'^$\n^$' $'one\n\n\ntwo'
  assert_matches $'^costs 5\\$\n^each$' $'costs 5$\neach'
  assert_matches $'^C:\\\\$\n^D:\\\\$' $'C:\\\nD:\\'
  assert_not_matches $'^one$\n^two$' $'one\nthree'
  assert_not_matches $'^one$\n^two$' $'one\ntwo more'
  assert_not_matches $'one\ntwo' 'one two'
  assert_not_matches $'^costs 5\\$\n^each$' $'costs 5\neach'
  assert_not_matches $'^C:\\\\$\n^D:' $'C:\\x\nD:'
}

function test_a_line_end_is_a_space_for_a_pattern() {
  assert_matches 'one[[:space:]]two' $'one\ntwo\nthree'
  assert_matches $'one[[:space:]]two\nthree' $'one\ntwo\nthree'
}

# In a language with UTF-8, some greps find nothing in a line with another byte, such as an
# accent in Latin-1, and the tr of macOS stops there.
function test_a_text_with_other_bytes_is_searched() {
  local LC_ALL=${LC_ALL:-}
  if bashunit::check_os::is_macos; then LC_ALL=en_US.UTF-8; fi

  assert_matches 'ERROR$' $'caf\351 ERROR'
  assert_matches 'ERROR two' $'caf\351 ERROR\ntwo'
  assert_matches $'ERROR\ntwo' $'caf\351 ERROR\ntwo'
  assert_not_matches $'ERROR\nthree' $'caf\351 ERROR\ntwo'
  assert_assertion_fails_with "to not match" assert_not_matches ERROR $'caf\351 ERROR'
  assert_string_matches_format 'caf%s ERROR' $'caf\351 ERROR'
  assert_string_matches_format $'%s ERROR\n%d' $'caf\351 ERROR\n2'
}

function test_unsuccessful_assert_matches() {
  assert_same \
    "$(bashunit::console_results::print_failed_test "Unsuccessful assert matches" "GNU/Linux" "to match" ".*Pinux*")" \
    "$(assert_matches ".*Pinux*" "GNU/Linux")"
}

function test_successful_assert_not_matches() {
  assert_empty "$(assert_not_matches ".*Pinux*" "GNU/Linux")"
}

function test_unsuccessful_assert_not_matches() {
  assert_same "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert not matches" "GNU/Linux" "to not match" ".*Linu*")" \
    "$(assert_not_matches ".*Linu*" "GNU/Linux")"
}

function test_successful_assert_string_starts_with() {
  assert_empty "$(assert_string_starts_with "ho" "house")"
}

function test_unsuccessful_assert_string_starts_with() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert string starts with" "pause" "to start with" "hou")" \
    "$(assert_string_starts_with "hou" "pause")"
}

function test_successful_assert_string_not_starts_with() {
  assert_empty "$(assert_string_not_starts_with "hou" "pause")"
}

function test_unsuccessful_assert_string_not_starts_with() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert string not starts with" "house" "to not start with" "ho")" \
    "$(assert_string_not_starts_with "ho" "house")"
}

function test_unsuccessful_assert_string_not_starts_with_several_lines_keeps_the_test_label() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Unsuccessful assert string not starts with several lines keeps the test label" \
      $'abc\nzzz' "to not start with" "a")" \
    "$(assert_string_not_starts_with "a" "abc" "zzz")"
}

function test_successful_assert_string_ends_with() {
  assert_empty "$(assert_string_ends_with "bar" "foobar")"
}

function test_unsuccessful_assert_string_ends_with() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert string ends with" "foobar" "to end with" "foo")" \
    "$(assert_string_ends_with "foo" "foobar")"
}

function test_successful_assert_string_not_ends_with() {
  assert_empty "$(assert_string_not_ends_with "foo" "foobar")"
}

function test_unsuccessful_assert_string_not_ends_with() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert string not ends with" "foobar" "to not end with" "bar")" \
    "$(assert_string_not_ends_with "bar" "foobar")"
}

# Characterization: the haystack join must strip trailing newlines (the behavior
# $(printf '%s\n' ...) gave), preserve internal newlines, and join multiple args
# with newlines. These pin the contract the fork-free join must keep.
function test_assert_contains_ignores_trailing_newlines_in_haystack() {
  assert_empty "$(assert_contains "bar" "$(printf 'foobar')"$'\n')"
  assert_empty "$(assert_contains "bar" "foobar"$'\n\n\n')"
}

function test_assert_string_ends_with_ignores_trailing_newlines_in_haystack() {
  assert_empty "$(assert_string_ends_with "bar" "foobar"$'\n')"
  assert_empty "$(assert_string_ends_with "bar" "foobar"$'\n\n\n')"
}

function test_a_newline_at_the_end_is_found_when_it_is_part_of_the_text_to_find() {
  assert_empty "$(assert_contains $'bar\n' $'foobar\n')"
  assert_empty "$(assert_contains $'\nbar\n' $'foo\nbar\n\n')"
  assert_empty "$(assert_contains $'bar\nbaz\n' "foobar" $'baz\n')"
  assert_empty "$(assert_string_ends_with $'bar\n' $'foobar\n')"
  assert_empty "$(assert_string_starts_with $'foo\n' $'foo\n')"
}

function test_a_newline_at_the_end_fails_the_opposite_assertions() {
  assert_not_empty "$(assert_not_contains $'bar\n' $'foobar\n')"
  assert_not_empty "$(assert_not_contains $'\n' $'foobar\n')"
  assert_not_empty "$(assert_string_not_ends_with $'bar\n' $'foobar\n')"
  assert_not_empty "$(assert_string_not_starts_with $'foo\n' $'foo\n')"
}

function test_a_newline_at_the_end_that_is_not_there_is_not_found() {
  assert_not_empty "$(assert_contains $'bar\n' "foobar")"
  assert_not_empty "$(assert_string_ends_with $'bar\n\n' $'foobar\n')"
  assert_empty "$(assert_not_contains $'bar\n' "foobar")"
}

function test_assert_contains_preserves_internal_newlines_in_haystack() {
  assert_empty "$(assert_contains "b" "a"$'\n'"b"$'\n'"c")"
}

function test_assert_contains_joins_multiple_haystack_args_with_newlines() {
  assert_empty "$(assert_contains "b" "a" "b" "c")"
  assert_empty "$(assert_string_ends_with "c" "a" "b" "c")"
}

function test_assert_string_start_end_with_special_chars() {
  assert_empty "$(assert_string_starts_with "foo." "foo.bar")"
  assert_empty "$(assert_string_ends_with ".bar" "foo.bar")"
}

function test_assert_string_start_end_with_special_chars_fail() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Assert string start end with special chars fail" "fooX" "to start with" "foo.")" \
    "$(assert_string_starts_with "foo." "fooX")"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Assert string start end with special chars fail" "fooX" "to end with" ".bar")" \
    "$(assert_string_ends_with ".bar" "fooX")"
}

function test_successful_assert_string_matches_format_with_digit() {
  assert_empty "$(assert_string_matches_format "%d items found" "42 items found")"
}

function test_successful_assert_string_matches_format_with_string() {
  assert_empty "$(assert_string_matches_format "Hello %s" "Hello world")"
}

function test_successful_assert_string_matches_format_with_hex() {
  assert_empty "$(assert_string_matches_format "Color: %x" "Color: ff00ab")"
}

function test_successful_assert_string_matches_format_with_float() {
  assert_empty "$(assert_string_matches_format "Value: %f" "Value: 3.14")"
}

function test_successful_assert_string_matches_format_with_signed_integer() {
  assert_empty "$(assert_string_matches_format "Offset: %i" "Offset: -42")"
}

function test_successful_assert_string_matches_format_with_scientific() {
  assert_empty "$(assert_string_matches_format "Result: %e" "Result: 1.5e10")"
}

function test_successful_assert_string_matches_format_with_literal_percent() {
  assert_empty "$(assert_string_matches_format "100%% done" "100% done")"
}

function test_successful_assert_string_matches_format_with_multiple_placeholders() {
  assert_empty "$(assert_string_matches_format "%s has %d items at %f each" "cart has 5 items at 9.99 each")"
}

function test_unsuccessful_assert_string_matches_format() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Unsuccessful assert string matches format" \
      "hello world" "to match format" "%d items")" \
    "$(assert_string_matches_format "%d items" "hello world")"
}

# grep compares line by line, so one line that matches was enough.
function test_a_format_matches_a_text_with_several_lines_as_a_whole() {
  assert_string_matches_format $'total: %d\nfailed: %d' $'total: 3\nfailed: 9'
  assert_string_matches_format 'a%sb' $'a\nb'
  assert_string_matches_format '' ''
  assert_string_not_matches_format 'total: %d' $'total: 3\nerror'
  assert_assertion_fails_with "to match format" assert_string_matches_format 'total: %d' $'total: 3\nerror'
  assert_assertion_fails_with "to match format" \
    assert_string_matches_format $'total: %d\nfailed: 0' $'total: 3\nfailed: 9'
  assert_assertion_fails_with "to not match format" \
    assert_string_not_matches_format $'a%db\nc' $'a1b\nc'
}

function test_successful_assert_string_not_matches_format() {
  assert_empty "$(assert_string_not_matches_format "%d items" "hello world")"
}

function test_unsuccessful_assert_string_not_matches_format() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Unsuccessful assert string not matches format" \
      "42 items" "to not match format" "%d items")" \
    "$(assert_string_not_matches_format "%d items" "42 items")"
}

# Guarded on the same predicate the production code uses: `shopt -u nocasematch`
# is itself an "invalid shell option name" error on Bash 3.0, so these tests
# cannot even set up there -- and on 3.0 the tr path runs, where there is no
# option to leak.
#
# nocasematch is a global shell option, so the fast path in
# assert_contains_ignore_case has to leave it exactly as it found it -- a user's
# test file may have set it deliberately, and silently clearing it would change
# how their own `case` statements match.
function test_assert_contains_ignore_case_leaves_nocasematch_unset_when_it_was_unset() {
  if ! bashunit::assert::_supports_nocasematch; then
    bashunit::skip "nocasematch requires Bash 3.1+"
    return
  fi

  shopt -u nocasematch

  assert_contains_ignore_case "world" "Hello WORLD"

  if shopt -q nocasematch; then
    bashunit::fail "nocasematch leaked ON into the caller"
  fi
}

function test_assert_contains_ignore_case_leaves_nocasematch_set_when_it_was_set() {
  if ! bashunit::assert::_supports_nocasematch; then
    bashunit::skip "nocasematch requires Bash 3.1+"
    return
  fi

  shopt -s nocasematch

  assert_contains_ignore_case "world" "Hello WORLD"

  local still_set=1
  shopt -q nocasematch || still_set=0
  shopt -u nocasematch

  assert_equals "1" "$still_set"
}

# Non-ASCII folding is why the tr fallback cannot be replaced with a pure-bash
# A-Z loop: where the locale folds accented text, both nocasematch and tr do it
# and an ASCII-only loop would silently stop matching.
#
# Whether it folds at all is a property of the platform's locale, not of
# bashunit: under LC_ALL=C neither path folds, which is correct and is what Git
# Bash on Windows does. So the capability is probed first and the assertion is
# skipped where it does not apply, rather than pinning a UTF-8-only outcome.
function test_assert_contains_ignore_case_folds_non_ascii() {
  local folded
  folded=$(printf '%s' "ÑÜ" | tr '[:upper:]' '[:lower:]')
  if [ "$folded" != "ñü" ]; then
    bashunit::skip "locale does not fold non-ASCII case"
    return
  fi

  assert_contains_ignore_case "ñü" "Test ÑÜ string"
  assert_contains_ignore_case "ÑÜ" "test ñü string"
}
