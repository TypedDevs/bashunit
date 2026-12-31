#!/usr/bin/env bash
set -euo pipefail

# A test is a function whose name starts with a lowercase `test_`. A function that is not
# collected leaves the run green, so the docs and the code have to agree on this rule.

function set_up_before_script() {
  BASHUNIT_BIN="$(pwd)/bashunit"
}

function set_up() {
  WORKDIR="$(bashunit::temp_dir)"
}

# Without stderr, which names the functions that look like a test.
function _list() { # $1 = file contents
  printf '%s\n' "$1" >"$WORKDIR/n_test.sh"
  (cd "$WORKDIR" && "$BASHUNIT_BIN" --no-parallel --list n_test.sh 2>/dev/null) || true
}

# The name decides, and not the way to define the function.
function test_every_definition_style_is_collected_when_the_name_starts_with_test_() {
  local output
  output=$(_list '#!/usr/bin/env bash
function test_with_function_keyword_and_parens() { assert_same 1 1; }
test_with_parens_only() { assert_same 1 1; }
function test_without_parens { assert_same 1 1; }')

  assert_contains "test_with_function_keyword_and_parens" "$output"
  assert_contains "test_with_parens_only" "$output"
  assert_contains "test_without_parens" "$output"
}

function test_a_name_without_the_underscore_is_not_collected() {
  local output
  output=$(_list '#!/usr/bin/env bash
function testRenderAllTestsPassed { assert_same 1 1; }
function test_real_1() { assert_same 1 1; }')

  assert_contains "test_real_1" "$output"
  assert_not_contains "testRenderAllTestsPassed" "$output"
}

function test_the_prefix_is_case_sensitive() {
  local output
  output=$(_list '#!/usr/bin/env bash
function TEST_upper() { assert_same 1 1; }
function Test_mixed() { assert_same 1 1; }
function test_real_2() { assert_same 1 1; }')

  assert_contains "test_real_2" "$output"
  assert_not_contains "TEST_upper" "$output"
  assert_not_contains "Test_mixed" "$output"
}

# With `test` as the prefix, helpers with such a name would run as tests.
function test_a_helper_named_like_a_test_is_left_alone() {
  local output
  output=$(_list '#!/usr/bin/env bash
function testdata_path() { echo /tmp; }
function test_real_3() { assert_same 1 1; }')

  assert_contains "test_real_3" "$output"
  assert_not_contains "testdata_path" "$output"
}

# Bash takes almost any character in the name of a function, so the code that reads the file as
# text has to know these names too.
function provide_unusual_names() {
  bashunit::data_set test_sum_::1::
  bashunit::data_set test_año
  bashunit::data_set test_with-dash
  bashunit::data_set test_with.dot
}

function _run() {
  (cd "$WORKDIR" && "$BASHUNIT_BIN" --skip-env-file --no-color "$@" 2>&1) || true
}

# @data_provider provide_unusual_names
function test_annotations_have_an_effect_for_an_unusual_name() {
  local output
  {
    printf '%s\n' 'function rows() { bashunit::data_set one; bashunit::data_set two; }' \
      'function test_usual_4() { assert_same 1 1; }' '# @tag slow' '# @data_provider rows'
    printf 'function %s() { assert_contains "$1" "one two"; assert_not_empty "$1"; }\n' "$1"
  } >"$WORKDIR/n_test.sh"

  output="$(_run n_test.sh)"
  assert_contains "Tests:      3 passed, 3 total" "$output"

  output="$(_run --exclude-tag slow n_test.sh)"
  assert_contains "Tests:      1 passed, 1 total" "$output"
}

# Files with many annotated tests use an index.
function test_annotations_have_an_effect_for_an_unusual_name_among_many_tests() {
  local i output
  {
    echo 'function rows() { bashunit::data_set one; }'
    for ((i = 1; i <= 66; i++)); do
      printf '# @data_provider rows\nfunction test_%s() { assert_same one "$1"; }\n' "$i-ñ"
    done
  } >"$WORKDIR/n_test.sh"

  output="$(_run --parallel n_test.sh)"

  assert_contains "Tests:      66 passed, 66 total" "$output"
  assert_not_contains "identifier" "$output"
}

# @data_provider provide_lines
function test_a_line_selects_the_test_that_it_belongs_to() {
  printf '%s\n' 'function test_line_first() { assert_same 1 1; }' \
    'function test_line_sum_::1::() {' '  assert_same 1 1' '}' \
    'function test_line_without_parens {' '  assert_same 1 1' '}' \
    'test_line_año() {' '  assert_same 1 1' '}' \
    'function test_line_first_again() { assert_same 1 1; }' >"$WORKDIR/n_test.sh"

  assert_contains "n_test.sh::$2"$'\n'"1 test" "$(_run --list "n_test.sh:$1")"
}

function provide_lines() {
  bashunit::data_set 1 test_line_first
  bashunit::data_set 3 test_line_sum_%3A%3A1%3A%3A
  bashunit::data_set 6 test_line_without_parens
  bashunit::data_set 9 test_line_año
}

# @data_provider provide_unusual_names
function test_a_second_test_with_an_unusual_name_is_reported() {
  printf 'function %s() { assert_same 1 1; }\n' "$1" "$1" >"$WORKDIR/n_test.sh"

  assert_contains "Duplicate functions: $1 (lines 1, 2)" "$(_run n_test.sh)"
}

function test_an_array_is_not_a_second_test() {
  printf '%s\n' 'test_files=()' 'test_files=()' 'test_real_5() { assert_same 1 1; }' >"$WORKDIR/n_test.sh"

  local output
  output="$(_run n_test.sh)"

  assert_contains "Tests:      1 passed, 1 total" "$output"
  assert_not_contains "Duplicate" "$output"
}

function test_the_settings_of_a_benchmark_have_an_effect_without_the_function_keyword() {
  printf '%s\n' '# @revs=3 @its=2' 'bench_plain() { :; }' >"$WORKDIR/n_bench.sh"

  assert_matches "bench_plain +3 +2 " "$(cd "$WORKDIR" && "$BASHUNIT_BIN" bench --skip-env-file --no-color n_bench.sh)"
}

function provide_definition_annotation_modes() {
  bashunit::data_set --no-parallel
  bashunit::data_set --parallel
}

# @data_provider provide_definition_annotation_modes
function test_mixed_definition_forms_keep_annotations_tags_and_header_counts() {
  local fixture="$WORKDIR/mixed_test.sh"
  printf '%s\n' 'function provide_keyword_rows() { bashunit::data_set one; bashunit::data_set two; }
function test_keyword_with_parentheses() { assert_true true; }
test_only_parentheses() { assert_true true; }
# @data_provider provide_keyword_rows
function test_keyword_provider { assert_same 1 "$#"; }
# @skip not ready
function test_keyword_skipped { assert_true false; }
# @tag slow
function test_keyword_tagged { assert_true true; }' >"$fixture"
  local output
  output=$("$BASHUNIT_BIN" "$1" --skip-env-file --no-color "$fixture" 2>&1)
  assert_successful_code "$?"
  assert_contains 'Tests: 6' "$output"
  assert_contains '5 passed' "$output"
  assert_contains '1 skipped' "$output"
  assert_contains '6 total' "$output"
  output=$("$BASHUNIT_BIN" "$1" --skip-env-file --no-color --tag slow "$fixture" 2>&1)
  assert_successful_code "$?"
  assert_contains '1 passed' "$output"
  assert_contains '1 total' "$output"
}

# awk takes an argument such as x=1_test.sh for a variable, and then reads stdin.
function test_annotations_work_in_a_file_with_an_equals_sign_in_its_name() {
  printf '%s\n' 'function rows() { bashunit::data_set 1; bashunit::data_set 2; }' '# @tag equals' \
    '# @data_provider rows' 'function test_in_equals_file() { assert_not_empty "$1"; }' >"$WORKDIR/x=1_test.sh"

  assert_contains "Tests:      2 passed, 2 total" "$(_run --tag equals x=1_test.sh </dev/null)"
  assert_contains "x=1_test.sh::test_in_equals_file" "$(_run --list x=1_test.sh:4 </dev/null)"
}
