#!/usr/bin/env bash

# In a file with "# bashunit: errexit", a failed assertion has to end the test, so each
# one must return a status. The check goes over all of them, because nothing else shows an
# assertion that returns 0 there.

function set_up_before_script() {
  ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
}

function set_up() {
  bashunit::spy never_called
  bashunit::spy called_once
  called_once
  cd "$(bashunit::temp_dir)" || return
  mkdir folder
  echo "text" >file
  echo "text" >folder/same
  echo "#!/bin/sh" >script.sh
  chmod +x script.sh
  : >empty
  echo "other" >snapshot
}

# A call of each assertion that fails.
function _failing_calls() {
  cat <<'EOF'
assert_array_contains x "a" "b"
assert_array_length 3 "a" "b"
assert_array_not_contains a "a" "b"
assert_arrays_equal 1 -- 2
assert_assertion_fails assert_same 1 1
assert_assertion_fails_with "text" assert_same 1 2
assert_assertion_passes assert_same 1 2
assert_between 1 2 3
assert_command_available no_such_command
assert_command_not_found cat
assert_contains x abc
assert_contains_ignore_case x abc
assert_date_after 2024-01-02 2024-01-01
assert_date_before 2024-01-01 2024-01-02
assert_date_equals 2024-01-01 2024-01-02
assert_date_equals "no date" 2024-01-01
assert_date_equals 2024-01-01 "no date"
assert_date_within_delta 2024-01-01 2024-01-09 1
assert_date_within_range 2024-01-01 2024-01-02 2024-01-09
assert_directory_exists none
assert_directory_not_exists folder
assert_duration true -1
assert_duration_greater_than true 100000
assert_duration_less_than true 0
assert_empty x
assert_equals 1 2
assert_exec true --exit 3
assert_exit_code 3
assert_false true
assert_file_contains file other
assert_file_exists none
assert_file_not_contains file text
assert_file_not_exists file
assert_file_permissions 000 file
assert_files_equals file empty
assert_files_not_equals file folder/same
assert_general_error
assert_greater_or_equal_than 3 1
assert_greater_than 3 1
assert_have_been_called never_called
assert_have_been_called no_spy
assert_have_been_called_nth_with 1 called_once x
assert_have_been_called_nth_with 2 called_once
assert_have_been_called_times 3 called_once
assert_have_been_called_with called_once x
assert_have_been_called_with never_called x
assert_have_been_called_with_any called_once x
assert_have_been_called_with_args called_once x
assert_have_never_been_called called_once
assert_is_directory none
assert_is_directory_empty .
assert_is_directory_not_empty folder/none
assert_is_directory_not_readable folder
assert_is_directory_not_writable folder
assert_is_directory_readable none
assert_is_directory_writable none
assert_is_file none
assert_is_file_empty file
assert_is_file_executable file
assert_is_file_not_empty empty
assert_is_file_not_executable ./script.sh
assert_is_file_not_readable file
assert_is_file_not_writable file
assert_is_file_readable none
assert_is_file_writable none
assert_is_symlink file
assert_less_or_equal_than 1 3
assert_less_than 1 3
assert_line_count 3 a
assert_match_snapshot text ./snapshot
assert_match_snapshot_ignore_colors text ./snapshot
assert_matches '^x' abc
assert_not_between 1 3 2
assert_not_called called_once
assert_not_contains a abc
assert_not_empty ""
assert_not_equals 1 1
assert_not_matches '^a' abc
assert_not_same 1 1
assert_same 1 2
assert_string_ends_with x abc
assert_string_matches_format '%d' abc
assert_string_not_ends_with c abc
assert_string_not_matches_format '%d' 12
assert_string_not_starts_with a abc
assert_string_starts_with x abc
assert_successful_code "" "" 3
assert_symlink_to /x file
assert_true false
assert_unsuccessful_code "" "" 0
assert_within_delta 1 9 2
bashunit::assert_that a b false
bashunit::assertion_failed a b
bashunit::fail x
EOF
  if ! bashunit::check_os::is_windows; then
    ln -s file link
    echo "assert_is_not_symlink link"
  fi
  if command -v jq >/dev/null 2>&1; then
    cat <<'EOF'
assert_json_contains '.a' 1 '{"a": 2}'
assert_json_equals '{"a": 1}' '{"a": 2}'
assert_json_key_exists '.b' '{"a": 2}'
assert_json_key_not_exists '.a' '{"a": 2}'
assert_json_length 3 '.' '{"a": 2}'
EOF
  fi
}

# Prints the calls that return 0.
function _calls_without_a_status() {
  local call
  while IFS= read -r call; do
    if (eval "$call") >/dev/null 2>&1; then
      echo "$call"
    fi
  done <<<"$(_failing_calls)"
}

function test_a_failed_assertion_returns_a_status_with_errexit() {
  local _BASHUNIT_PROVIDER_MAP_ERREXIT=true

  assert_empty "$(_calls_without_a_status)"
}

function test_the_calls_have_each_assertion() {
  local calls missing="" assertion
  calls=$'\n'"$(_failing_calls)"
  for assertion in $(cd "$ROOT_DIR" && find src -name '*.sh' -exec "$GREP" -hoE '^function assert_[a-z_]+' {} + |
    awk '{ print $2 }'); do
    case "$assertion$calls" in
    assert_json_* | assert_is_not_symlink* | assert_match_named_snapshot*) ;;
    *$'\n'"$assertion "* | *$'\n'"$assertion"$'\n'*) ;;
    *) missing="$missing $assertion" ;;
    esac
  done

  assert_empty "$missing"
}
