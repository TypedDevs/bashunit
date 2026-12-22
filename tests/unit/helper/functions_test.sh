#!/usr/bin/env bash
# shellcheck disable=SC2317
# shellcheck disable=SC2329

function tear_down() {
  bashunit::helper::unset_if_exists fake_function
}

function tear_down_after_script() {
  bashunit::helper::unset_if_exists dummy_function
}

function dummy_function() {
  echo "dummy_function executed"
}

function test_dummy_function_is_executed_with_execute_function_if_exists() {
  local function_name='dummy_function'

  assert_same "dummy_function executed" "$(bashunit::helper::execute_function_if_exists "$function_name")"
}

function test_no_function_is_executed_with_execute_function_if_exists() {
  local function_name='not_existing_function'

  assert_empty "$(bashunit::helper::execute_function_if_exists "$function_name")"
}

function test_successful_unset_if_exists_non_existent_function() {
  assert_successful_code "$(bashunit::helper::unset_if_exists "fake_function")"
}

function test_successful_unset_if_exists() {
  function fake_function() {
    return 0
  }

  assert_successful_code "$(bashunit::helper::unset_if_exists "fake_function")"
}

# Bash 3.0 needs other means for a name with `::`.
function lib::functions_fixture() { echo "one  two"; }

function test_is_function_knows_a_namespaced_function() {
  bashunit::helper::is_function lib::functions_fixture
  assert_same 0 "$?"
  assert_same 1 "$(bashunit::helper::is_function lib::missing || echo 1)"
  assert_same 1 "$(bashunit::helper::is_function cat || echo 1)"
}

function test_function_source_can_be_evaluated() {
  local source
  source="$(bashunit::helper::function_source lib::functions_fixture)"
  unset -f lib::functions_fixture

  eval "$source"

  assert_same "one  two" "$(lib::functions_fixture)"
}

function test_get_function_line_number_of_a_namespaced_function() {
  local file=${BASH_SOURCE[0]} line
  line="$(grep -n '^function lib::functions_fixture' "$file")"

  assert_same "${line%%:*}" "$(bashunit::helper::get_function_line_number lib::functions_fixture "$file")"
}
