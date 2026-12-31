#!/usr/bin/env bash

# shellcheck disable=SC2034

function test_add_and_get_tests_passed() {
  local tests_passed
  tests_passed=$(
    _BASHUNIT_TESTS_PASSED=0

    bashunit::state::add_tests_passed
    bashunit::state::get_tests_passed
  )

  assert_same "1" "$tests_passed"
}

function test_add_and_get_tests_failed() {
  local tests_failed
  tests_failed=$(
    _BASHUNIT_TESTS_FAILED=0

    bashunit::state::add_tests_failed
    bashunit::state::get_tests_failed
  )

  assert_same "1" "$tests_failed"
}

function test_add_and_get_tests_skipped() {
  local tests_skipped
  tests_skipped=$(
    _BASHUNIT_TESTS_SKIPPED=0

    bashunit::state::add_tests_skipped
    bashunit::state::get_tests_skipped
  )

  assert_same "1" "$tests_skipped"
}

function test_add_and_get_tests_incomplete() {
  local tests_incomplete
  tests_incomplete=$(
    _BASHUNIT_TESTS_INCOMPLETE=0

    bashunit::state::add_tests_incomplete
    bashunit::state::get_tests_incomplete
  )

  assert_same "1" "$tests_incomplete"
}

function test_add_and_get_tests_snapshot() {
  local tests_snapshot
  tests_snapshot=$(
    _BASHUNIT_TESTS_SNAPSHOT=0

    bashunit::state::add_tests_snapshot
    bashunit::state::get_tests_snapshot
  )

  assert_same "1" "$tests_snapshot"
}

function test_add_twice_and_get_tests_snapshot() {
  local tests_snapshot
  tests_snapshot=$(
    _BASHUNIT_TESTS_SNAPSHOT=0

    bashunit::state::add_tests_snapshot
    bashunit::state::add_tests_snapshot
    bashunit::state::get_tests_snapshot
  )

  assert_same "2" "$tests_snapshot"
}

function test_add_and_get_assertions_passed() {
  local assertions_passed
  assertions_passed=$(
    _BASHUNIT_ASSERTIONS_PASSED=0

    bashunit::state::add_assertions_passed
    echo "$_BASHUNIT_ASSERTIONS_PASSED"
  )

  assert_same "1" "$assertions_passed"
}

function test_add_and_get_assertions_failed() {
  local assertions_failed
  assertions_failed=$(
    _BASHUNIT_ASSERTIONS_FAILED=0

    bashunit::state::add_assertions_failed
    bashunit::state::get_assertions_failed
  )

  assert_same "1" "$assertions_failed"
}

function test_add_and_get_assertions_skipped() {
  local assertions_skipped
  assertions_skipped=$(
    _BASHUNIT_ASSERTIONS_FAILED=0

    bashunit::state::add_assertions_skipped
    echo "$_BASHUNIT_ASSERTIONS_SKIPPED"
  )

  assert_same "1" "$assertions_skipped"
}

function test_add_and_get_assertions_incomplete() {
  local assertions_incomplete
  assertions_incomplete=$(
    _BASHUNIT_ASSERTIONS_INCOMPLETE=0

    bashunit::state::add_assertions_incomplete
    echo "$_BASHUNIT_ASSERTIONS_INCOMPLETE"
  )

  assert_same "1" "$assertions_incomplete"
}

function test_add_and_get_assertions_snapshot() {
  local assertions_snapshot
  assertions_snapshot=$(
    _BASHUNIT_ASSERTIONS_SNAPSHOT=0

    bashunit::state::add_assertions_snapshot
    echo "$_BASHUNIT_ASSERTIONS_SNAPSHOT"
  )

  assert_same "1" "$assertions_snapshot"
}

function test_add_twice_and_get_assertions_snapshot() {
  local assertions_snapshot
  assertions_snapshot=$(
    _BASHUNIT_ASSERTIONS_SNAPSHOT=0

    bashunit::state::add_assertions_snapshot
    bashunit::state::add_assertions_snapshot
    echo "$_BASHUNIT_ASSERTIONS_SNAPSHOT"
  )

  assert_same "2" "$assertions_snapshot"
}

function test_set_and_is_duplicated_test_functions_found() {
  local duplicated_test_functions_found
  duplicated_test_functions_found=$(
    _BASHUNIT_DUPLICATED_TEST_FUNCTIONS_FOUND=false

    bashunit::state::set_duplicated_test_functions_found
    bashunit::state::is_duplicated_test_functions_found
  )

  assert_true "$duplicated_test_functions_found"
}

function test_set_and_get_file_with_duplicated_function_names() {
  local file_with_duplicated_function_names
  file_with_duplicated_function_names=$(
    _BASHUNIT_FILE_WITH_DUPLICATED_FUNCTION_NAMES=""

    bashunit::state::set_file_with_duplicated_function_names "test_path/file_name_test.sh"
    bashunit::state::get_file_with_duplicated_function_names
  )

  assert_same "test_path/file_name_test.sh" "$file_with_duplicated_function_names"
}

function test_set_and_get_duplicated_function_names_one_name() {
  local duplicated_function_names
  duplicated_function_names=$(
    _BASHUNIT_DUPLICATED_FUNCTION_NAMES=""

    bashunit::state::set_duplicated_function_names "duplicated_test_name"
    bashunit::state::get_duplicated_function_names
  )

  assert_same "duplicated_test_name" "$duplicated_function_names"
}

function test_set_and_get_duplicated_function_names_multiply_names() {
  local test_names="duplicated_test_function1
duplicated_test_function2
duplicated_test_function3"

  local duplicated_function_names
  duplicated_function_names=$(
    _BASHUNIT_DUPLICATED_FUNCTION_NAMES=""

    bashunit::state::set_duplicated_function_names "$test_names"
    bashunit::state::get_duplicated_function_names
  )

  assert_same "$test_names" "$duplicated_function_names"
}

function test_set_duplicated_functions_merged() {
  local test_function_name="test_function_name"
  local test_file_name="test_file_name.sh"

  duplicated_test_functions_found=$(
    _BASHUNIT_DUPLICATED_TEST_FUNCTIONS_FOUND=false

    bashunit::state::set_duplicated_functions_merged "$test_file_name" "$test_function_name"
    bashunit::state::is_duplicated_test_functions_found
  )

  assert_true "$duplicated_test_functions_found"

  local duplicated_function_names
  duplicated_function_names=$(
    _BASHUNIT_DUPLICATED_FUNCTION_NAMES=""

    bashunit::state::set_duplicated_functions_merged "$test_file_name" "$test_function_name"
    bashunit::state::get_duplicated_function_names
  )
  assert_same "$test_function_name" "$duplicated_function_names"

  local file_with_duplicated_function_names
  file_with_duplicated_function_names=$(
    _BASHUNIT_FILE_WITH_DUPLICATED_FUNCTION_NAMES=""

    bashunit::state::set_duplicated_functions_merged "$test_file_name" "$test_function_name"
    bashunit::state::get_file_with_duplicated_function_names
  )

  assert_same "$test_file_name" "$file_with_duplicated_function_names"
}

function test_initialize_assertions_count() {
  bashunit::mock tr echo "abc123"

  local export_assertions_count
  export_assertions_count=$(
    _BASHUNIT_ASSERTIONS_PASSED=10
    _BASHUNIT_ASSERTIONS_FAILED=5
    _BASHUNIT_ASSERTIONS_SKIPPED=42
    _BASHUNIT_ASSERTIONS_INCOMPLETE=12
    _BASHUNIT_ASSERTIONS_SNAPSHOT=33

    bashunit::state::initialize_assertions_count
    bashunit::state::export_subshell_context
  )

  assert_same "##ASSERTIONS_FAILED=0\
##ASSERTIONS_PASSED=0\
##ASSERTIONS_SKIPPED=0\
##ASSERTIONS_INCOMPLETE=0\
##ASSERTIONS_SNAPSHOT=0\
##TEST_EXIT_CODE=0\
##TEST_HOOK_FAILURE=\
##TEST_HOOK_MESSAGE=\
##TEST_TITLE=\
##TEST_OUTPUT=\
##" \
    "$export_assertions_count"
}

function test_export_assertions_count() {
  bashunit::mock tr echo "abc123"

  local export_assertions_count
  export_assertions_count=$(
    _BASHUNIT_ASSERTIONS_PASSED=10
    _BASHUNIT_ASSERTIONS_FAILED=5
    _BASHUNIT_ASSERTIONS_SKIPPED=42
    _BASHUNIT_ASSERTIONS_INCOMPLETE=12
    _BASHUNIT_ASSERTIONS_SNAPSHOT=33
    _BASHUNIT_ASSERTIONS_SNAPSHOT=33
    _BASHUNIT_TEST_EXIT_CODE=1
    _BASHUNIT_TEST_OUTPUT="something"

    bashunit::state::export_subshell_context
  )

  assert_same "##ASSERTIONS_FAILED=5\
##ASSERTIONS_PASSED=10\
##ASSERTIONS_SKIPPED=42\
##ASSERTIONS_INCOMPLETE=12\
##ASSERTIONS_SNAPSHOT=33\
##TEST_EXIT_CODE=1\
##TEST_HOOK_FAILURE=\
##TEST_HOOK_MESSAGE=\
##TEST_TITLE=\
##TEST_OUTPUT=$(echo -n "something" | base64)##" \
    "$export_assertions_count"
}

function test_encode_field_returns_empty_for_empty_value() {
  bashunit::state::encode_field ""
  assert_same "" "$_BASHUNIT_STATE_ENCODED_OUT"
}

function test_encode_field_round_trips_a_plain_value() {
  bashunit::state::encode_field "hello world"
  assert_same "hello world" "$(bashunit::helper::decode_base64 "$_BASHUNIT_STATE_ENCODED_OUT")"
}

function test_encode_field_round_trips_a_multiline_value() {
  local value
  value="$(printf 'line one\nline two')"
  bashunit::state::encode_field "$value"
  assert_same "$value" "$(bashunit::helper::decode_base64 "$_BASHUNIT_STATE_ENCODED_OUT")"
}

function test_encode_field_round_trips_a_value_with_ansi_codes() {
  local value
  value="$(printf '\033[31mred\033[0m')"
  bashunit::state::encode_field "$value"
  assert_same "$value" "$(bashunit::helper::decode_base64 "$_BASHUNIT_STATE_ENCODED_OUT")"
}

function test_decode_base64_returns_empty_for_empty_value() {
  assert_same "" "$(bashunit::helper::decode_base64 "")"
}

# --- layering ------------------------------------------------------------------
# The state module owns counters and the per-test payload. It rendered progress
# lines until #868, which was both a layering inversion and the sole reason for
# the state -> parallel call cycle #862 broke. Grepped rather than exercised, so
# the edge cannot come back through a path no test happens to cover. Globbed over
# the whole module: pointed at a single file it would pass vacuously the moment
# that file is split or renamed.
function test_state_does_not_call_the_renderer_or_parallel() {
  # `|| true`: no match is the passing case, and grep exiting 1 would sink the
  # whole pipeline under --strict's pipefail.
  local offenders
  offenders=$({ "$GREP" -oE "bashunit::(console_results|console_header|parallel|runner)::[a-z_]+" \
    src/state/*.sh || true; } | sort -u | tr '\n' ' ')

  assert_same "" "${offenders% }"
}

# The greps in this file only mean something if `src/state/*.sh` actually resolves
# to real files. #946 moved state.sh once already while a path-shaped contract
# stayed green, checking nothing; the fix was globbing the whole module instead of
# one file. That still goes vacuous if the *module itself* is ever renamed or
# moved: an unmatched glob is passed to grep as its own literal, unexpanded
# string, which fails "No such file", is swallowed by `|| true` above and below,
# and reports a clean pass having scanned zero lines.
function test_state_module_glob_resolves_to_real_files() {
  set -- src/state/*.sh

  assert_file_exists "$1"
}

# state and assert call each other: assert -> state (recording pass/fail) is the
# expected, dominant direction. The reverse exists too, narrowly:
# bashunit::assert_once's marker (src/assert/once.sh) shares state's per-test reset
# lifecycle, so state calls exactly two assert:: functions to participate in it --
# once_reset (cleared on the same per-test reset state already does) and
# once_is_absorbing (gates whether a pass is counted or absorbed into an open
# marker). That is a deliberate, narrow, already-shipped exception (#921) -- not
# license for state to reach into assert generally. Anything else here is the same
# layering shape as the console/parallel/runner cycle above (#868/#862).
function test_state_only_calls_the_documented_assert_once_functions() {
  # `|| true` on both greps: no match is the passing case for the second one (every
  # line got excluded), and the first one the same way as the test above.
  local offenders
  offenders=$({ "$GREP" -ohE "bashunit::assert::[a-z_]+" src/state/*.sh || true; } |
    sort -u |
    { "$GREP" -vFx -e "bashunit::assert::once_reset" -e "bashunit::assert::once_is_absorbing" \
      || true; } | tr '\n' ' ')

  assert_same "" "${offenders% }"
}

function test_add_and_get_tests_flaky() {
  local tests_flaky
  tests_flaky=$(
    _BASHUNIT_TESTS_FLAKY=0

    bashunit::state::add_tests_flaky
    bashunit::state::get_tests_flaky
  )

  assert_same "1" "$tests_flaky"
}

function test_plain_output_puts_every_result_on_its_own_line() {
  local _BASHUNIT_TEST_OUTPUT=""
  bashunit::state::add_test_output failed " line1"
  bashunit::state::add_test_output skipped line2
  bashunit::state::add_test_output snapshot $'line3\n'

  bashunit::state::plain_output_to_slot "$_BASHUNIT_TEST_OUTPUT"

  assert_same $' line1\nline2\nline3\n' "$_BASHUNIT_STATE_PLAIN_OUTPUT_OUT"
}

function test_plain_output_keeps_a_text_that_looks_like_a_type() {
  local _BASHUNIT_TEST_OUTPUT=""
  bashunit::state::add_test_output failed "got '[failed] job'"
  bashunit::state::add_test_output skipped "[incomplete] job"

  bashunit::state::plain_output_to_slot "$_BASHUNIT_TEST_OUTPUT"

  assert_same $'got \x27[failed] job\x27\n[incomplete] job' "$_BASHUNIT_STATE_PLAIN_OUTPUT_OUT"
}

# On a system without base64, openssl does its work in both directions.
function test_encode_field_works_with_openssl_only() {
  bashunit::skip_unless_command openssl
  local _BASHUNIT_BASE64="" _BASHUNIT_BASE64_WRAP_FLAG=false
  # Longer than a line of base64, which openssl reads only when it is told to.
  local value=$'first line\n'
  while [ "${#value}" -lt 3000 ]; do value="$value 0123456789"; done

  bashunit::state::encode_field "$value"

  assert_not_contains $'\n' "$_BASHUNIT_STATE_ENCODED_OUT"
  assert_same "$value" "$(bashunit::helper::decode_base64 "$_BASHUNIT_STATE_ENCODED_OUT")"
}
