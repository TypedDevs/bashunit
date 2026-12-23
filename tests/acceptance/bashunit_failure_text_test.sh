#!/usr/bin/env bash
set -euo pipefail

# What a failure says: the values of the row that failed, and values with several
# lines as they are instead of a word diff of things that nobody compared.

function set_up_before_script() {
  BASHUNIT_BIN="$PWD/bashunit"
}

function set_up() {
  DIR="$(bashunit::temp_dir)"
}

function _file() {
  printf '%s\n' "$@" >"$DIR/a_test.sh"
}

# Without the time, which cuts a passing line to the width of the terminal.
function _run() {
  OUTPUT="$(cd "$DIR" && BASHUNIT_SHOW_EXECUTION_TIME=false "$BASHUNIT_BIN" --skip-env-file --no-color \
    "$@" a_test.sh 2>&1)" || true
}

function provide_modes() {
  bashunit::data_set --no-parallel
  bashunit::data_set --parallel
}

# @data_provider provide_modes
function test_a_failed_row_shows_its_values() {
  _file 'function rows() { bashunit::data_set 2 2 4; bashunit::data_set 2 2 5; }' '# @data_provider rows' \
    'function test_adds() { assert_same "$3" "$(($1 + $2))"; }' 'function test_without_rows() { assert_same 1 2; }'

  _run "$1"

  assert_contains "✓ Passed: Adds ('2', '2', '4')" "$OUTPUT"
  assert_contains $'\n'"✗ Failed: Adds ('2', '2', '5')"$'\n' "$OUTPUT"
  assert_contains "|✗ Failed: Adds ('2', '2', '5')"$'\n' "$OUTPUT"
  assert_contains $'\n'"✗ Failed: Without rows"$'\n' "$OUTPUT"
}

function test_rows_that_do_not_pass_show_their_values() {
  _file 'function rows() { bashunit::data_set a; }' \
    '# @data_provider rows' 'function test_err() { nope_cmd; }' \
    '# @data_provider rows' 'function test_skip() { bashunit::skip "later"; }' \
    '# @data_provider rows' 'function test_todo() { bashunit::todo "later"; }' \
    '# @data_provider rows' 'function test_risk() { :; }'

  _run --no-parallel

  assert_contains "✗ Error: Err ('a')"$'\n' "$OUTPUT"
  assert_contains "↷ Skipped: Skip ('a')" "$OUTPUT"
  assert_contains "✒ Incomplete: Todo ('a')" "$OUTPUT"
  assert_contains "⚠ Risky: Risk ('a')" "$OUTPUT"
}

# The name already says it.
function test_a_failed_row_with_its_values_in_the_name_shows_them_once() {
  _file 'function rows() { bashunit::data_set 7; }' '# @data_provider rows' \
    'function test_is_even_::1::() { assert_same 0 "$(($1 % 2))"; }'

  _run --no-parallel

  assert_contains $'\n'"✗ Failed: Is even '7'"$'\n' "$OUTPUT"
}

function test_long_values_of_a_row_are_cut() {
  _file "function rows() { bashunit::data_set \$'one\\ntwo' \"\$(printf '%060d' 7)\"; }" '# @data_provider rows' \
    'function test_cut() { assert_same 1 2; }' '# @data_provider rows' 'function test_cut_green() { assert_same 1 1; }'

  _run --no-parallel

  assert_contains $'\n'"✗ Failed: Cut ('one…', '0000000000000000000000000000000000000000…')"$'\n' "$OUTPUT"
  assert_contains "✓ Passed: Cut green ('one…', '0000000000000000000000000000000000000000…')" "$OUTPUT"
}

function test_a_cut_value_of_a_row_leaves_no_color_on() {
  _file "function rows() { bashunit::data_set \$'\\E[31mred\\nmore\\E[0m'; }" '# @data_provider rows' \
    'function test_red() { assert_same 1 2; }'

  _run --no-parallel

  assert_contains $'\n'"✗ Failed: Red ('red…')"$'\n' "$OUTPUT"
}

function test_values_of_a_row_do_not_stay_for_the_next_file() {
  _file 'function rows() { bashunit::data_set stale; }' '# @data_provider rows' \
    'function test_row() { assert_same 1 1; }'
  printf '%s\n' 'assert_same 1 2' 'function test_next() { assert_same 1 1; }' >"$DIR/b_test.sh"

  _run --no-parallel b_test.sh
  assert_contains "✗ Failed: Assert same"$'\n' "$OUTPUT"

  OUTPUT="$(cd "$DIR" && "$BASHUNIT_BIN" --skip-env-file --no-color --no-parallel a_test.sh b_test.sh 2>&1)" || true
  assert_contains "✗ Failed: Assert same"$'\n' "$OUTPUT"
}

function test_backslashes_of_a_row_stay_in_the_lists_of_the_summary() {
  _file 'function rows() { bashunit::data_set "C:\new\temp"; }' \
    '# @data_provider rows' 'function test_later() { bashunit::skip "see C:\new"; }' \
    '# @data_provider rows' 'function test_pending() { bashunit::todo "see C:\new"; }'

  _run --no-parallel --show-skipped --show-incomplete

  assert_contains "|↷ Skipped: Later ('C:\\new\\temp')    see C:\\new" "$OUTPUT"
  assert_contains "|✒ Incomplete: Pending ('C:\\new\\temp')    see C:\\new" "$OUTPUT"
}

function test_values_of_a_row_do_not_stay_for_a_hook() {
  _file 'function rows() { bashunit::data_set a; }' '# @data_provider rows' 'function test_row() { assert_same 1 1; }' \
    'function tear_down_after_script() { assert_same 1 2; }'

  _run --no-parallel

  assert_contains "✗ Failed: Assert same"$'\n' "$OUTPUT"
  assert_contains "✗ Error: Tear down after script"$'\n' "$OUTPUT"
}

# @data_provider provide_texts
function test_a_text_with_several_lines_is_shown_as_it_is() {
  _file "TEXT=\$'alpha\\nbeta'" "function test_text() { $1; }"

  _run --no-parallel

  assert_contains $'✗ Failed: Text\n'"$2"$'\n    at a_test.sh:2' "$OUTPUT"
}

function provide_texts() {
  bashunit::data_set 'assert_contains "missing" "$TEXT"' \
    $'    Expected\n      alpha\n      beta\n    to contain \x27missing\x27'
  bashunit::data_set 'assert_contains "$TEXT" "gamma"' \
    $'    Expected \x27gamma\x27\n    to contain\n      alpha\n      beta'
  bashunit::data_set 'assert_empty "$TEXT"' \
    $'    Expected\n      alpha\n      beta\n    to be empty'
  bashunit::data_set 'assert_line_count 3 "$TEXT"' \
    $'    Expected\n      alpha\n      beta\n    to have a line count of 3, but it has 2'
}

function test_compared_texts_show_a_diff() {
  if ! bashunit::dependencies::has_git; then
    bashunit::skip "needs git" && return
  fi
  _file "TEXT=\$'alpha\\nbeta'" 'function test_compared() { assert_same "$TEXT" "${TEXT/beta/BETA}"; }'

  _run --no-parallel

  assert_contains $'    alpha\n    [-beta-]{+BETA+}\n    at a_test.sh:2' "$OUTPUT"
}

function test_without_diffs_compared_texts_are_shown_as_they_are() {
  _file "TEXT=\$'alpha\\nbeta'" 'function test_no_diff() { assert_same "$TEXT" "alpha"; }'

  BASHUNIT_NO_DIFF=true _run --no-parallel

  assert_contains $'    Expected\n      alpha\n      beta\n    but got  \x27alpha\x27\n' "$OUTPUT"
}

# @data_provider provide_invisible_differences
function test_a_difference_that_does_not_show_is_spelled_out() {
  _file "function test_invisible() { assert_same $1 $2; }"

  _run --no-parallel

  assert_contains "    Spaces or invisible characters differ: $3 and $4"$'\n' "$OUTPUT"
}

function provide_invisible_differences() {
  bashunit::data_set '"a b"' "\$'a b\\r'" 'a\ b' "\$'a b\\r'"
  bashunit::data_set '"a b"' "\$'a\\tb'" 'a\ b' "\$'a\\tb'"
  bashunit::data_set '"ab"' "\$'ab\\n'" 'ab' "\$'ab\\n'"
  bashunit::data_set '"red"' "\$'\\E[1;31mred\\E[0m'" 'red' "\$'\\E[1;31mred\\E[0m'"
  bashunit::data_set '"a b"' "\$'a\\302\\240b'" 'a\ b' "\$'a\\302\\240b'"
  bashunit::data_set '"ab"' "\$'a\\342\\200\\213b'" 'ab' "\$'a\\342\\200\\213b'"
  bashunit::data_set '"a b"' '"a  b"' 'a\ b' 'a\ \ b'
  bashunit::data_set '""' '" "' "''" '\ '
}

# @data_provider provide_parts_that_seem_to_be_there
function test_a_part_that_only_seems_to_be_there_is_explained() {
  _file "TEXT=\$'\\E[32m1 passed\\E[0m, 1 total\\nin 3 ms'" "function test_part() { $1; }"

  _run --no-parallel

  assert_contains $'\n    Only colors, spaces or invisible characters differ.\n' "$OUTPUT"
}

function provide_parts_that_seem_to_be_there() {
  bashunit::data_set 'assert_contains "1 passed, 1 total" "$TEXT"'
  bashunit::data_set 'assert_contains "total in 3" "$TEXT"'
  bashunit::data_set 'assert_contains_ignore_case "1 passed, 1 total" "$TEXT"'
  bashunit::data_set 'assert_string_starts_with "1 passed" "$TEXT"'
  bashunit::data_set 'assert_string_ends_with "in 3  ms" "$TEXT"'
}

# @data_provider provide_visible_differences
function test_a_difference_that_shows_gets_no_hint() {
  _file "function test_visible() { $1; }"

  _run --no-parallel

  assert_contains "✗ Failed: Visible" "$OUTPUT"
  assert_not_contains "characters differ" "$OUTPUT"
}

function provide_visible_differences() {
  bashunit::data_set 'assert_same "a b" "ab"'
  bashunit::data_set 'assert_same a b'
  bashunit::data_set 'assert_arrays_equal "a b" -- a b'
  bashunit::data_set 'assert_contains "b c" "a b"'
  bashunit::data_set 'assert_contains " " "a"'
  bashunit::data_set 'assert_string_starts_with "b" "a  b"'
  bashunit::data_set 'assert_string_ends_with "a" "a  b"'
  # The value is the path of the file here, not its text.
  bashunit::data_set ': >empty.log; assert_file_contains empty.log empty'
}

function test_a_message_with_several_lines_is_shown_below_its_label() {
  _file "function test_message() { bashunit::fail \$'first\\nsecond'; }"

  _run --no-parallel

  assert_contains $'✗ Failed: Message\n    Message:\n      first\n      second\n    at a_test.sh:1' "$OUTPUT"
}

function test_colored_texts_that_differ_get_no_hint() {
  _file "function test_colored() { assert_same \$'\\E[31mred\\E[0m' \$'\\E[31mgreen\\E[0m'; }"

  _run --no-parallel

  assert_contains "✗ Failed: Colored" "$OUTPUT"
  assert_not_contains "characters differ" "$OUTPUT"
}
