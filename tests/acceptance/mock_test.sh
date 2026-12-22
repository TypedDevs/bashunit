#!/usr/bin/env bash
set -euo pipefail

# The mocks and spies of the first test must be gone in the second.
function test_runner_clear_mocks_first() {
  bashunit::mock ls echo foo
  assert_same "foo" "$(ls)"

  bashunit::spy ps
  ps foo bar
  assert_have_been_called_times 1 ps
}

function test_runner_clear_mocks_second() {
  assert_not_equals "foo" "$(ls)"
  # The spy registered by the first test is gone, so a call assertion on `ps`
  # now reports an unregistered spy rather than zero calls.
  assert_same \
    "$(bashunit::console_results::print_failed_test "Runner clear mocks second" "ps" \
      "was never registered as a spy; call it first with" "bashunit::spy ps")" \
    "$(assert_have_been_called_times 0 ps)"
}
