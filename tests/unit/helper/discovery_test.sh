#!/usr/bin/env bash
# shellcheck disable=SC2317
# shellcheck disable=SC2329

function test_get_functions_to_run_no_filter_should_return_all_functions() {
  # Bash 3.0 compatible: separate declaration and assignment
  local functions
  functions=("prefix_function1" "prefix_function2" "other_function" "prefix_function3")

  assert_same "prefix_function1 prefix_function2 prefix_function3" \
    "$(bashunit::helper::get_functions_to_run "prefix" "" "${functions[*]}")"
}

function test_get_functions_to_run_with_filter_should_return_matching_functions() {
  local functions
  functions=("prefix_function1" "prefix_function2" "other_function" "prefix_function3")

  assert_same "prefix_function1" "$(bashunit::helper::get_functions_to_run "prefix" "function1" "${functions[*]}")"
}

function test_get_functions_to_run_filter_no_matching_functions_should_return_empty() {
  local functions
  functions=("prefix_function1" "prefix_function2" "other_function" "prefix_function3")

  assert_same "" "$(bashunit::helper::get_functions_to_run "prefix" "nonexistent" "${functions[*]}")"
}

function test_get_functions_to_run_fail_when_duplicates() {
  local functions
  functions=("prefix_function1" "prefix_function1")

  assert_general_error "$(bashunit::helper::get_functions_to_run "prefix" "" "${functions[*]}")"
}

function test_check_duplicate_functions_with_duplicates() {
  local file
  file="$(bashunit::current_dir)/../fixtures/duplicate_functions.sh"

  assert_general_error "$(bashunit::helper::check_duplicate_functions "$file")"
}

function test_check_duplicate_functions_with_the_brace_on_the_next_line() {
  local file detail
  file="$(bashunit::temp_file duplicate_next_line).sh"
  printf 'function %s()\n{\n  :\n}\nfunction %s()\n{\n  :\n}\n' \
    test_twice test_twice >"$file"

  assert_general_error "$(bashunit::helper::check_duplicate_functions "$file")"

  detail=$(
    bashunit::helper::check_duplicate_functions "$file" >/dev/null 2>&1 || true
    bashunit::state::get_duplicated_function_details
  )
  assert_contains "test_twice (lines 1, 5)" "$detail"
}

function test_check_duplicate_functions_with_a_comment_before_the_brace() {
  local file detail
  file="$(bashunit::temp_file duplicate_comment_line).sh"
  printf 'function %s() # first\n{\n  :\n}\nfunction %s() # second\n{\n  :\n}\n' \
    test_twice test_twice >"$file"

  detail=$(
    bashunit::helper::check_duplicate_functions "$file" >/dev/null 2>&1 || true
    bashunit::state::get_duplicated_function_details
  )
  assert_contains "test_twice (lines 1, 5)" "$detail"
}

# Call inside $( ), so the locale does not reach the other tests.
function _use_utf8_locale() {
  export LC_ALL=en_US.UTF-8 2>/dev/null
}

# BSD awk stops at a byte that is invalid in the current locale.
function test_check_duplicate_functions_survives_a_byte_outside_the_locale() {
  local file fn=test_duplicate_after_latin1
  file="$(bashunit::temp_file)"
  printf '# Author: Jos\351\nfunction %s() { :; }\nfunction %s() { :; }\n' "$fn" "$fn" >"$file"

  local names
  names="$(
    _use_utf8_locale
    bashunit::helper::check_duplicate_functions "$file" >/dev/null 2>&1 || true
    bashunit::state::get_duplicated_function_names
  )"

  assert_same "$fn" "$names"
}

function test_check_duplicate_functions_without_duplicates() {
  local file
  file="$(bashunit::current_dir)/../fixtures/no_duplicate_functions.sh"

  assert_successful_code "$(bashunit::helper::check_duplicate_functions "$file")"
}

function test_check_duplicate_functions_without_function_keyword() {
  local file
  file="$(bashunit::current_dir)/../fixtures/no_function_keyword_duplicates.sh"

  assert_general_error "$(bashunit::helper::check_duplicate_functions "$file")"
}

function test_check_duplicate_functions_reports_each_duplicate_name_sorted() {
  local file names
  file="$(bashunit::current_dir)/../fixtures/multiple_duplicate_functions.sh"

  # Isolate the state mutation in a subshell; report the stored duplicate names.
  names=$(
    bashunit::helper::check_duplicate_functions "$file" >/dev/null 2>&1 || true
    bashunit::state::get_duplicated_function_names
  )

  assert_same "test_alpha
test_beta" "$names"
}

function test_find_files_recursive_given_file() {
  local path
  path="tests/unit/fixtures/tests/example1_test.sh"

  local result
  result=$(bashunit::helper::find_files_recursive "$path")

  assert_same "tests/unit/fixtures/tests/example1_test.sh" "$result"
}

function test_find_files_recursive_given_dir() {
  local path
  path="tests/unit/fixtures/tests"

  local result
  result=$(bashunit::helper::find_files_recursive "$path")

  assert_same "tests/unit/fixtures/tests/example1_test.sh
tests/unit/fixtures/tests/example2_test.sh
tests/unit/fixtures/tests/example3_test.bash" \
    "$result"
}

function test_find_files_recursive_given_wildcard() {
  local path
  path="tests/unit/fixtures/tests/*2_test.sh"

  local result
  result=$(bashunit::helper::find_files_recursive "$path")

  assert_same "tests/unit/fixtures/tests/example2_test.sh" "$result"
}

function test_find_files_recursive_given_bash_extension() {
  local path
  path="tests/unit/fixtures/tests/*3_test.bash"

  local result
  result=$(bashunit::helper::find_files_recursive "$path")

  assert_same "tests/unit/fixtures/tests/example3_test.bash" "$result"
}

function test_find_files_recursive_given_wildcard_in_a_path_with_spaces() {
  local base
  base=$(bashunit::temp_dir "spaced")
  local dir="$base/a dir with spaces"
  mkdir -p "$dir"
  touch "$dir/first_test.sh" "$dir/second_test.sh"

  local result
  result=$(bashunit::helper::find_files_recursive "$dir/*")

  assert_same "$dir/first_test.sh
$dir/second_test.sh" "$result"
}

function test_find_files_recursive_given_wildcard_does_not_evaluate_the_path() {
  local dir
  dir=$(bashunit::temp_dir "unevaluated")
  touch "$dir/marker_test.sh"

  # A `;`-bearing path must be treated as data, never as shell syntax.
  local result
  result=$(bashunit::helper::find_files_recursive "$dir/*;echo pwned" 2>/dev/null || true)

  assert_not_contains "pwned" "$result"
}

function test_to_run_with_filter_matching_string_in_function_name() {
  local functions
  functions=("test_my_awesome_function" "test_your_awesome_function" "test_so_lala_function")

  assert_same "test_your_awesome_function" \
    "$(bashunit::helper::get_functions_to_run "test" "test_your_awesome_function" "${functions[*]}")"

  assert_same "test_my_awesome_function test_your_awesome_function" \
    "$(bashunit::helper::get_functions_to_run "test" "awesome" "${functions[*]}")"
}

function test_filters_strip_only_a_leading_test_prefix() {
  local functions filter
  functions=(test_latest_version test_other)
  for filter in latest_version test_latest_version version; do
    assert_same test_latest_version "$(bashunit::helper::get_functions_to_run test "$filter" "${functions[*]}")"
  done

  BASHUNIT_EXCLUDE_FILTER=latest_version
  assert_same test_other "$(bashunit::helper::get_functions_to_run test '' "${functions[*]}")"
  BASHUNIT_EXCLUDE_FILTER=''
  _BASHUNIT_CLI_EXCLUDE_FILTERS=(latest_version)
  assert_same test_other "$(bashunit::helper::get_functions_to_run test '' "${functions[*]}")"
}

function helpers_test::find_total_in_subshell() {
  # "bashunit::helper::find_total_tests" needs the "data_set" function, so we have to source globals.sh first.
  # Paths are cwd-relative (repo root), not the inherited $BASHUNIT_ROOT_DIR: under
  # `build.sh --verify` the running binary's root dir has no src/ (#834). The helper module's
  # index resolves its own children through $BASHUNIT_ROOT_DIR, so the subshell repoints that
  # at the repo root it is already reading src/ from.
  _BASHUNIT_RUN_OUTPUT_DIR="$(bashunit::temp_dir)" bash -c 'BASHUNIT_ROOT_DIR="$PWD" && export BASHUNIT_ROOT_DIR
source src/system/bash.sh; source src/system/dependencies.sh; source src/api/globals.sh
source "$1"; shift; bashunit::helper::find_total_tests "$@"' \
    bash "src/helper/index.sh" "$@"
}

function test_find_total_tests_no_files() {
  assert_same "0" "$(helpers_test::find_total_in_subshell)"
}

function test_find_total_tests_simple_file() {
  local file
  file="$(bashunit::current_dir)/../fixtures/find_total_tests/simple_fixture.sh"

  assert_same "2" "$(helpers_test::find_total_in_subshell "" "$file")"
}

function test_find_total_tests_counts_a_skipped_test_once() {
  local file
  file="$(bashunit::temp_file)"
  cat >"$file" <<'EOF'
function provide_three() { echo 1; echo 2; echo 3; }
# @skip not now
# @data_provider provide_three
function test_skipped_with_rows() { :; }
# @data_provider provide_three
function test_with_rows() { :; }
EOF

  assert_same "4" "$(helpers_test::find_total_in_subshell "" "$file")"
}

function test_find_total_tests_simple_file_bash() {
  local file
  file="$(bashunit::current_dir)/../fixtures/find_total_tests/simple_fixture.bash"

  assert_same "2" "$(helpers_test::find_total_in_subshell "" "$file")"
}

function test_find_total_tests_with_provider() {
  local file
  file="$(bashunit::current_dir)/../fixtures/find_total_tests/provider_fixture.sh"

  assert_same "3" "$(helpers_test::find_total_in_subshell "" "$file")"
}

function test_find_total_tests_multiple_files() {
  local file1
  local file2
  file1="$(bashunit::current_dir)/../fixtures/find_total_tests/simple_fixture.sh"
  file2="$(bashunit::current_dir)/../fixtures/find_total_tests/provider_fixture.sh"

  assert_same "5" "$(helpers_test::find_total_in_subshell "" "$file1" "$file2")"
}

function test_find_total_tests_with_filter() {
  local file1
  local file2
  file1="$(bashunit::current_dir)/../fixtures/find_total_tests/simple_fixture.sh"
  file2="$(bashunit::current_dir)/../fixtures/find_total_tests/provider_fixture.sh"

  assert_same "3" "$(helpers_test::find_total_in_subshell "with_provider" "$file1" "$file2")"
}

# Counting used to source every file a second time, just to run `compgen -A
# function` in a subshell -- 671ms over this repo's 240 files, before a single
# test ran, and it re-ran every data provider on the way (#1347). A file whose
# functions the provider scan can already see is counted from that scan.
# The duplicate guard used to be a substring match, so a name that another
# already-selected name starts with read as a duplicate and the whole file
# selected nothing. Only definition order exposes it: `compgen` is sorted, so a
# prefix always came first there (#1347).
function test_get_functions_to_run_does_not_call_a_prefix_a_duplicate() {
  local actual
  actual="$(bashunit::helper::get_functions_to_run "test" "" \
    "test_alpha_extended test_alpha")"

  assert_same "test_alpha_extended test_alpha" "$actual"
}

function test_get_functions_to_run_still_rejects_a_real_duplicate() {
  local status=0
  bashunit::helper::get_functions_to_run "test" "" \
    "test_alpha test_alpha" >/dev/null || status=$?

  assert_same "1" "$status"
}

function test_find_total_tests_does_not_source_a_static_file() {
  local dir
  dir="$(bashunit::temp_dir)"
  local marker="$dir/was_sourced"
  local fixture="$dir/static_count_fixture.sh"
  {
    echo "echo x >>\"$marker\""
    echo 'function test_a() { :; }'
    echo 'function test_b() { :; }'
  } >"$fixture"

  local total
  total="$(helpers_test::find_total_in_subshell "" "$fixture")"

  assert_same "2" "$total"
  assert_file_not_exists "$marker"
}

# A provider's row count is only knowable by running it, so those files keep
# the sourcing path.
function test_find_total_tests_sources_a_file_with_a_provider() {
  local dir
  dir="$(bashunit::temp_dir)"
  local marker="$dir/was_sourced"
  local fixture="$dir/provider_count_fixture.sh"
  {
    echo "echo x >>\"$marker\""
    echo 'function provider_rows() { echo 1; echo 2; echo 3; }'
    echo '# @data_provider provider_rows'
    echo 'function test_rows() { :; }'
  } >"$fixture"

  local total
  total="$(helpers_test::find_total_in_subshell "" "$fixture")"

  assert_same "3" "$total"
  assert_file_exists "$marker"
}

# A static scan cannot see a function `eval`, a nested `source` or a
# conditional definition creates, and a header that disagrees with the run is
# worse than a slow one. Those files fall back to sourcing.
function test_find_total_tests_sources_a_file_that_defines_functions_dynamically() {
  local dir
  dir="$(bashunit::temp_dir)"
  local marker="$dir/was_sourced"
  local fixture="$dir/dynamic_count_fixture.sh"
  {
    echo "echo x >>\"$marker\""
    echo 'eval "function test_evaled() { :; }"'
    echo 'function test_plain() { :; }'
  } >"$fixture"

  local total
  total="$(helpers_test::find_total_in_subshell "" "$fixture")"

  assert_same "2" "$total"
  assert_file_exists "$marker"
}

function test_parse_file_path_filter_plain_path() {
  bashunit::helper::parse_file_path_filter "tests/unit/example_test.sh"

  assert_same "tests/unit/example_test.sh" "$_BASHUNIT_HELPER_PARSED_PATH_OUT"
  assert_same "" "$_BASHUNIT_HELPER_PARSED_FILTER_OUT"
}

function test_parse_file_path_filter_with_double_colon() {
  bashunit::helper::parse_file_path_filter "tests/unit/example_test.sh::test_my_function"

  assert_same "tests/unit/example_test.sh" "$_BASHUNIT_HELPER_PARSED_PATH_OUT"
  assert_same "test_my_function" "$_BASHUNIT_HELPER_PARSED_FILTER_OUT"
}

function test_parse_file_path_filter_with_line_number() {
  bashunit::helper::parse_file_path_filter "tests/unit/example_test.sh:42"

  assert_same "tests/unit/example_test.sh" "$_BASHUNIT_HELPER_PARSED_PATH_OUT"
  assert_same "__line__:42" "$_BASHUNIT_HELPER_PARSED_FILTER_OUT"
}

function test_parse_file_path_filter_colon_followed_by_non_number() {
  bashunit::helper::parse_file_path_filter "tests/unit/example_test.sh:foo"

  assert_same "tests/unit/example_test.sh:foo" "$_BASHUNIT_HELPER_PARSED_PATH_OUT"
  assert_same "" "$_BASHUNIT_HELPER_PARSED_FILTER_OUT"
}

function test_parse_file_path_filter_with_colon_in_path() {
  bashunit::helper::parse_file_path_filter "/path/to:weird/example_test.sh::test_func"

  assert_same "/path/to:weird/example_test.sh" "$_BASHUNIT_HELPER_PARSED_PATH_OUT"
  assert_same "test_func" "$_BASHUNIT_HELPER_PARSED_FILTER_OUT"
}

function test_find_function_at_line_first_function() {
  local file
  file="$(bashunit::current_dir)/../fixtures/find_total_tests/simple_fixture.sh"

  assert_same "test_first" "$(bashunit::helper::find_function_at_line "$file" 4)"
}

function test_find_function_at_line_second_function() {
  local file
  file="$(bashunit::current_dir)/../fixtures/find_total_tests/simple_fixture.sh"

  assert_same "test_second" "$(bashunit::helper::find_function_at_line "$file" 8)"
}

function test_find_function_at_line_exact_function_line() {
  local file
  file="$(bashunit::current_dir)/../fixtures/find_total_tests/simple_fixture.sh"

  assert_same "test_first" "$(bashunit::helper::find_function_at_line "$file" 3)"
}

function test_find_function_at_line_with_a_byte_outside_the_locale() {
  local file fn=test_line_with_latin1
  file="$(bashunit::temp_file)"
  printf 'function %s_before() { :; }\nfunction %s() { echo "caf\351"; }\n' "$fn" "$fn" >"$file"

  assert_same "$fn" "$(
    _use_utf8_locale
    bashunit::helper::find_function_at_line "$file" 2
  )"
}

function test_find_function_at_line_before_any_function() {
  local file
  file="$(bashunit::current_dir)/../fixtures/find_total_tests/simple_fixture.sh"

  assert_same "" "$(bashunit::helper::find_function_at_line "$file" 1)"
}

function test_find_function_at_line_nonexistent_file() {
  local exit_code=0
  bashunit::helper::find_function_at_line "/nonexistent/file.sh" 10 2>/dev/null || exit_code=$?
  assert_same 1 "$exit_code"
}

function test_get_function_line_number_returns_the_definition_line() {
  # shellcheck disable=SC2317  # invoked indirectly via declare -F
  function _bashunit_line_fixture() { :; }

  local line
  line="$(bashunit::helper::get_function_line_number _bashunit_line_fixture)"

  assert_matches '^[0-9]+$' "$line"
}

function test_get_function_line_number_preserves_caller_extdebug() {
  # extdebug is toggled inside a subshell so the assertion never enables it in
  # the test runner's shell. The helper must not turn it off for its caller.
  local state
  state=$(
    shopt -s extdebug
    bashunit::helper::get_function_line_number test_get_function_line_number_preserves_caller_extdebug >/dev/null
    if shopt -q extdebug; then echo "on"; else echo "off"; fi
  )

  assert_same "on" "$state"
}

# --exclude-filter: the name-based counterpart of --exclude-tag (#1009).
# The value is read from BASHUNIT_EXCLUDE_FILTER so that the header count and
# the runner apply the same selection without threading a new argument through
# every call site.
_ORIG_EXCLUDE_FILTER=""

function _with_exclude_filter() { # $1 exclude value, $2.. get_functions_to_run args
  local value="$1"
  shift
  _ORIG_EXCLUDE_FILTER="${BASHUNIT_EXCLUDE_FILTER:-}"
  BASHUNIT_EXCLUDE_FILTER="$value"
  bashunit::helper::get_functions_to_run "$@"
  BASHUNIT_EXCLUDE_FILTER="$_ORIG_EXCLUDE_FILTER"
}

function test_exclude_filter_removes_matching_functions() {
  # Bash 3.0 compatible: separate declaration and assignment
  local functions
  functions=("prefix_alpha" "prefix_beta" "prefix_gamma")

  assert_same "prefix_alpha prefix_gamma" \
    "$(_with_exclude_filter "beta" "prefix" "" "${functions[*]}")"
}

function test_exclude_filter_keeps_everything_when_nothing_matches() {
  # Bash 3.0 compatible: separate declaration and assignment
  local functions
  functions=("prefix_alpha" "prefix_beta")

  assert_same "prefix_alpha prefix_beta" \
    "$(_with_exclude_filter "nope" "prefix" "" "${functions[*]}")"
}

function test_exclude_filter_is_or_across_comma_separated_values() {
  # Bash 3.0 compatible: separate declaration and assignment
  local functions
  functions=("prefix_alpha" "prefix_beta" "prefix_gamma")

  assert_same "prefix_gamma" \
    "$(_with_exclude_filter "alpha,beta" "prefix" "" "${functions[*]}")"
}

function test_exclude_filter_wins_over_the_include_filter() {
  # Bash 3.0 compatible: separate declaration and assignment
  local functions
  functions=("prefix_user_list" "prefix_user_admin")

  assert_same "prefix_user_list" \
    "$(_with_exclude_filter "admin" "prefix" "user" "${functions[*]}")"
}

function test_exclude_filter_can_empty_the_selection() {
  # Bash 3.0 compatible: separate declaration and assignment
  local functions
  functions=("prefix_alpha")

  assert_same "" \
    "$(_with_exclude_filter "alpha" "prefix" "" "${functions[*]}")"
}

# Symmetry with --filter, which strips a leading test_ from the value.
function test_exclude_filter_tolerates_a_test_prefix_in_the_value() {
  # Bash 3.0 compatible: separate declaration and assignment
  local functions
  functions=("test_alpha" "test_beta")

  assert_same "test_beta" \
    "$(_with_exclude_filter "test_alpha" "test" "" "${functions[*]}")"
}

function test_no_exclude_filter_keeps_previous_behaviour() {
  # Bash 3.0 compatible: separate declaration and assignment
  local functions
  functions=("prefix_alpha" "prefix_beta")

  assert_same "prefix_alpha prefix_beta" \
    "$(_with_exclude_filter "" "prefix" "" "${functions[*]}")"
}

function test_duplicate_keyword_only_definitions_are_reported() {
  local file fn=test_duplicate_without_parens
  file="$(bashunit::temp_file)"
  printf 'function %s { :; }\nfunction %s\n{ :; }\n' "$fn" "$fn" >"$file"
  assert_general_error "$(bashunit::helper::check_duplicate_functions "$file")"
}

function test_duplicate_definitions_with_comments_and_subshell_bodies_are_reported() {
  local file fn=test_duplicate_body_forms
  file="$(bashunit::temp_file)"
  printf 'function %s () # a note\n{ :; }\n%s() ( : )\n' "$fn" "$fn" >"$file"
  assert_general_error "$(bashunit::helper::check_duplicate_functions "$file")"
}

function test_get_functions_to_run_to_slot_clears_the_previous_result_on_a_duplicate() {
  bashunit::helper::get_functions_to_run_to_slot "test" "" "test_a test_b"
  assert_same "test_a test_b" "$_BASHUNIT_HELPER_FUNCTIONS_TO_RUN_OUT"

  local status=0
  bashunit::helper::get_functions_to_run_to_slot "test" "" "test_a test_a" || status=$?

  assert_same 1 "$status"
  assert_empty "$_BASHUNIT_HELPER_FUNCTIONS_TO_RUN_OUT"
}

function test_find_total_tests_ignores_what_a_file_prints_while_loading() {
  local dir
  dir="$(bashunit::temp_dir)"
  printf 'echo "loading helpers"\n' >"$dir/lib.sh"
  printf 'source "%s/lib.sh"\nfunction %s() { :; }\n' "$dir" test_after_output >"$dir/prints_test.sh"

  bashunit::helper::find_total_tests after_output "$dir/prints_test.sh" >/dev/null

  assert_same 1 "$_BASHUNIT_HELPER_TOTAL_TESTS_OUT"
}

function test_find_total_tests_counts_no_tests_in_a_file_that_exits_while_loading() {
  local dir
  dir="$(bashunit::temp_dir)"
  echo 'exit 0' >"$dir/script.sh"
  printf 'source "%s/script.sh"\nfunction %s() { :; }\n' "$dir" test_after_exit >"$dir/exits_test.sh"

  bashunit::helper::find_total_tests "" "$dir/exits_test.sh" >/dev/null

  assert_same 0 "$_BASHUNIT_HELPER_TOTAL_TESTS_OUT"
}
