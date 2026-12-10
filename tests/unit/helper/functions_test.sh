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

