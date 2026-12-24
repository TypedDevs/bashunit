#!/usr/bin/env bash
# shellcheck disable=SC2327
# shellcheck disable=SC2328
# shellcheck disable=SC2329

function test_successful_assert_not_empty() {
  assert_empty "$(assert_not_empty "a_random_string")"
}

function test_unsuccessful_assert_not_empty() {
  assert_same \
    "$(bashunit::console_results::print_failed_test "Unsuccessful assert not empty" "" "to not be empty")" \
    "$(assert_not_empty "")"
}

function test_successful_assert_not_same() {
  assert_empty "$(assert_not_same "1" "2")"
}

function test_unsuccessful_assert_not_same() {
  assert_same "$(bashunit::console_results::print_failed_test "Unsuccessful assert not same" "1" "to not be" "1")" \
    "$(assert_not_same "1" "1")"
}

function test_successful_assert_general_error() {
  function fake_function() {
    return 1
  }

  assert_empty "$(assert_general_error "$(fake_function)")"
}

function test_unsuccessful_assert_general_error() {
  function fake_function() {
    return 2
  }

  assert_same \
    "$(bashunit::console_results::print_failed_test "Unsuccessful assert general error" "2" "to be exactly" "1")" \
    "$(assert_general_error "$(fake_function)")"
}

function test_successful_assert_command_not_found() {
  assert_empty "$(assert_command_not_found "$(a_non_existing_function >/dev/null 2>&1)")"
}

function test_unsuccessful_assert_command_not_found() {
  function fake_function() {
    return 0
  }

  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert command not found" "0" "to be exactly" "127")" \
    "$(assert_command_not_found "$(fake_function)")"
}

function test_successful_assert_command_available_for_external_command() {
  assert_empty "$(assert_command_available bash)"
}

function test_successful_assert_command_available_for_builtin() {
  assert_empty "$(assert_command_available printf)"
}

function test_successful_assert_command_available_for_shell_function() {
  function available_shell_function() {
    # shellcheck disable=SC2317  # Never invoked: the assertion only resolves it.
    :
  }

  assert_empty "$(assert_command_available available_shell_function)"
}

function test_unsuccessful_assert_command_available_names_command() {
  local command_name="bashunit_command_that_does_not_exist"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Unsuccessful assert command available names command" \
      "$command_name" "to be available, but it was not found")" \
    "$(assert_command_available "$command_name")"
}

function test_unsuccessful_assert_command_available_with_custom_label() {
  assert_same \
    "$(bashunit::console_results::print_failed_test "my custom label" \
      "bashunit_command_that_does_not_exist" "to be available, but it was not found")" \
    "$(assert_command_available "bashunit_command_that_does_not_exist" "my custom label")"
}

function test_assert_command_available_moves_the_assertion_counters() {
  assert_assertion_passes assert_command_available printf
  assert_assertion_fails assert_command_available "bashunit_command_that_does_not_exist"
}

# The two never agree about the same command. Both run inside $() so their
# failures stay in the subshell instead of moving this test's counters.
function test_assert_command_available_is_the_inverse_of_assert_command_not_found() {
  # Missing: not_found passes on the 127, available fails.
  assert_empty "$(assert_command_not_found "$(bashunit_command_that_does_not_exist 2>/dev/null)")"
  assert_not_empty "$(assert_command_available "bashunit_command_that_does_not_exist")"

  # Present: available passes, not_found fails on the 0.
  assert_empty "$(assert_command_available printf)"
  assert_not_empty "$(assert_command_not_found "$(printf '')")"
}

function test_successful_assert_exec() {
  # shellcheck disable=SC2317
  function fake_command() {
    echo "Expected output"
    echo "Expected error" >&2
    return 1
  }

  assert_empty "$(assert_exec fake_command --exit 1 --stdout "Expected output" --stderr "Expected error")"
}

function test_unsuccessful_assert_exec() {
  # shellcheck disable=SC2317
  function fake_command() {
    echo "out"
    echo "err" >&2
    return 0
  }

  local expected="exit: 1"$'\n'"stdout: Expected"$'\n'"stderr: Expected error"
  local actual="exit: 0"$'\n'"stdout: out"$'\n'"stderr: err"

  assert_same \
    "$(bashunit::console_results::print_failed_test "Unsuccessful assert exec" "$expected" "but got " "$actual")" \
    "$(assert_exec fake_command --exit 1 --stdout "Expected" --stderr "Expected error")"
}

function test_successful_assert_array_contains() {
  local distros
  distros=(Ubuntu 123 Linux\ Mint)

  assert_empty "$(assert_array_contains "123" "${distros[@]}")"
}

function test_unsuccessful_assert_array_contains() {
  local distros
  distros=(Ubuntu 123 Linux\ Mint)

  assert_same "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert array contains" \
    "Ubuntu 123 Linux Mint" \
    "to contain" \
    "non_existing_element")" \
    "$(assert_array_contains "non_existing_element" "${distros[@]}")"
}

function test_successful_assert_array_not_contains() {
  local distros
  distros=(Ubuntu 123 Linux\ Mint)

  assert_empty "$(assert_array_not_contains "a_non_existing_element" "${distros[@]}")"
}

function test_unsuccessful_assert_array_not_contains() {
  local distros
  distros=(Ubuntu 123 Linux\ Mint)

  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert array not contains" "Ubuntu 123 Linux Mint" "to not contain" "123")" \
    "$(assert_array_not_contains "123" "${distros[@]}")"
}

function test_successful_assert_array_length() {
  local distros
  distros=(Ubuntu 123 Linux\ Mint)

  assert_empty "$(assert_array_length 3 "${distros[@]}")"
}

function test_successful_assert_array_length_with_empty_array() {
  # Passing no elements (expanding an empty array under `set -u` is an
  # "unbound variable" error on Bash 3.2, so we call it with just the length).
  assert_empty "$(assert_array_length 0)"
}

function test_unsuccessful_assert_array_length() {
  local distros
  distros=(Ubuntu 123 Linux\ Mint)

  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert array length" "Ubuntu 123 Linux Mint" "to have length 2, but it has 3")" \
    "$(assert_array_length 2 "${distros[@]}")"
}

function test_successful_assert_arrays_equal() {
  local expected_values
  expected_values=(Ubuntu 123 Linux\ Mint)
  local actual_values
  actual_values=(Ubuntu 123 Linux\ Mint)

  assert_empty "$(assert_arrays_equal "${expected_values[@]}" -- "${actual_values[@]}")"
}

function test_unsuccessful_assert_arrays_equal_with_different_lengths() {
  local expected_values
  expected_values=(Ubuntu 123 Linux\ Mint)
  local actual_values
  actual_values=(Ubuntu 123)

  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert arrays equal with different lengths" \
    "Ubuntu 123 Linux Mint" "but got " "Ubuntu 123" "Expected length" "3, actual length 2")" \
    "$(assert_arrays_equal "${expected_values[@]}" -- "${actual_values[@]}")"
}

function test_unsuccessful_assert_arrays_equal_with_different_elements() {
  local expected_values
  expected_values=(Ubuntu 123 Linux\ Mint)
  local actual_values
  actual_values=(Ubuntu 321 Linux\ Mint)

  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert arrays equal with different elements" \
    "Ubuntu 123 Linux Mint" "but got " "Ubuntu 321 Linux Mint" "Different index" "1")" \
    "$(assert_arrays_equal "${expected_values[@]}" -- "${actual_values[@]}")"
}

function test_successful_assert_line_count_empty_str() {
  assert_empty "$(assert_line_count 0 "")"
}

function test_successful_assert_line_count_one_line() {
  assert_empty "$(assert_line_count 1 "one line")"
}

function test_successful_assert_count_multiline() {
  local multiline_string="this is line one
  this is line two
  this is line three"

  assert_empty "$(assert_line_count 3 "$multiline_string")"
}

function test_successful_assert_line_count_multiline_string_in_one_line() {
  assert_empty "$(assert_line_count 4 "one\ntwo\nthree\nfour")"
}

function test_successful_assert_line_count_multiline_with_new_lines() {
  local multiline_str="this \n is \n a multiline \n in one
  \n
  this is line 7
  this is \n line nine
  "

  assert_empty "$(assert_line_count 10 "$multiline_str")"
}

# In Bash 5.0 to 5.2 with a UTF-8 locale, `read` takes the line end for a part of a letter.
function test_successful_assert_line_count_with_bytes_that_are_not_utf_8() {
  assert_empty "$(assert_line_count 3 $'caf\351\ntwo\na\303')"
  # Without any other program.
  assert_empty "$(export PATH=/none && assert_line_count 2 $'ñ\ntwo')"
}

function test_unsuccessful_assert_line_count() {
  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert line count" "one_line_string" "to have a line count of 10, but it has 1")" \
    "$(assert_line_count 10 "one_line_string")"
}

function test_assert_line_count_does_not_modify_existing_variable() {
  local additional_new_lines="original"
  assert_empty "$(assert_line_count 1 "one")"
  assert_same "original" "$additional_new_lines"
}

function test_successful_assert_exec_with_stdin() {
  # shellcheck disable=SC2317
  function prompt_command() {
    local name lang
    read -r name
    read -r lang
    echo "Your name is $name and you prefer $lang."
  }

  assert_empty "$(assert_exec prompt_command \
    --stdin "Chemaclass"$'\n'"Phel-Lang"$'\n' \
    --stdout "Your name is Chemaclass and you prefer Phel-Lang." \
    --exit 0)"
}

function test_successful_assert_exec_stdout_contains() {
  # shellcheck disable=SC2317
  function greet_command() {
    echo "Hello, World! Welcome to bashunit."
  }

  assert_empty "$(assert_exec greet_command --stdout-contains "bashunit")"
}

function test_unsuccessful_assert_exec_stdout_contains() {
  # shellcheck disable=SC2317
  function greet_command() {
    echo "Hello, World!"
  }

  local expected="exit: 0"$'\n'"stdout contains: bashunit"
  local actual="exit: 0"$'\n'"stdout: Hello, World!"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Unsuccessful assert exec stdout contains" "$expected" "but got " "$actual")" \
    "$(assert_exec greet_command --stdout-contains "bashunit")"
}

function test_successful_assert_exec_stdout_not_contains() {
  # shellcheck disable=SC2317
  function greet_command() {
    echo "Hello, World!"
  }

  assert_empty "$(assert_exec greet_command --stdout-not-contains "Delphi")"
}

function test_unsuccessful_assert_exec_stdout_not_contains() {
  # shellcheck disable=SC2317
  function greet_command() {
    echo "Hello, Delphi lovers!"
  }

  local expected="exit: 0"$'\n'"stdout not contains: Delphi"
  local actual="exit: 0"$'\n'"stdout: Hello, Delphi lovers!"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Unsuccessful assert exec stdout not contains" "$expected" "but got " "$actual")" \
    "$(assert_exec greet_command --stdout-not-contains "Delphi")"
}

function test_successful_assert_exec_stderr_contains() {
  # shellcheck disable=SC2317
  function warn_command() {
    echo "warning: low disk" >&2
  }

  assert_empty "$(assert_exec warn_command --stderr-contains "low disk")"
}

function test_unsuccessful_assert_exec_stderr_contains() {
  # shellcheck disable=SC2317
  function warn_command() {
    echo "ok" >&2
  }

  local expected="exit: 0"$'\n'"stderr contains: failure"
  local actual="exit: 0"$'\n'"stderr: ok"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Unsuccessful assert exec stderr contains" "$expected" "but got " "$actual")" \
    "$(assert_exec warn_command --stderr-contains "failure")"
}

function test_successful_assert_exec_stderr_not_contains() {
  # shellcheck disable=SC2317
  function warn_command() {
    echo "ok" >&2
  }

  assert_empty "$(assert_exec warn_command --stderr-not-contains "error")"
}

function test_unsuccessful_assert_exec_stderr_not_contains() {
  # shellcheck disable=SC2317
  function warn_command() {
    echo "fatal error" >&2
  }

  local expected="exit: 0"$'\n'"stderr not contains: error"
  local actual="exit: 0"$'\n'"stderr: fatal error"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Unsuccessful assert exec stderr not contains" "$expected" "but got " "$actual")" \
    "$(assert_exec warn_command --stderr-not-contains "error")"
}

function test_successful_assert_exec_interactive_prompt_flow() {
  # shellcheck disable=SC2317
  function question_command() {
    local name lang
    read -r name
    read -r lang
    echo "Your name is $name and you prefer $lang."
  }

  assert_empty "$(assert_exec question_command \
    --stdin "Chemaclass"$'\n'"Phel-Lang"$'\n' \
    --stdout-contains "Your name is Chemaclass and you prefer Phel-Lang." \
    --stdout-not-contains "Delphi" \
    --exit 0)"
}

# On Bash 3 a text of this size took minutes.
function test_assertions_are_fast_for_a_long_text() {
  local text="one line of a long text that a command printed" _
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
    text="$text"$'\n'"$text"
  done

  measure_cpu assert_contains "a long text" "$text"
  assert_less_than 5 "$CPU_SECONDS"

  measure_cpu assert_line_count 4096 "$text"
  assert_less_than 5 "$CPU_SECONDS"
}

function test_assert_line_count_counts_escaped_and_blank_lines() {
  assert_empty "$(assert_line_count 6 $'one\\ntwo\n\n\\n\nlast')"
}

# On Bash 3.2, the subshells of a shell that has used RANDOM start with the same number.
function test_an_assert_exec_can_run_inside_another_one() {
  : "$RANDOM"

  assert_exec 'assert_exec "echo in" --stdout in; echo out' --stdout out
}

function test_several_assert_exec_can_run_at_the_same_time() {
  : "$RANDOM"
  local i
  for i in 1 2 3; do
    (assert_exec "sleep 0.2; echo $i" --stdout "$i") &
  done

  wait
}

function test_assert_exec_works_with_noclobber() {
  set -C

  assert_exec "cat; echo err >&2" --stdin in --stdout in --stderr err
}

# Without the file, the command never ran, and the status of the failed redirect was its own.
function test_assert_exec_fails_when_it_has_no_file_for_the_output() {
  # shellcheck disable=SC2034 # The assertion uses it.
  local MKTEMP=false

  assert_assertion_fails assert_exec "exit 1" --exit 1
}
