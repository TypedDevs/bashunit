#!/usr/bin/env bash
# shellcheck disable=SC2155

function test_successful_assert_directory_exists() {
  local a_directory="$(bashunit::current_dir)"

  assert_empty "$(assert_directory_exists "$a_directory")"
}

function test_unsuccessful_assert_directory_exists() {
  local a_directory="a_random_directory_that_will_not_exist"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert directory exists" "$a_directory" "to exist, but it does not")" \
    "$(assert_directory_exists "$a_directory")"
}

function test_assert_directory_exists_should_not_work_with_files() {
  local a_file="$(bashunit::current_dir)/$(bashunit::current_filename)"

  assert_same "$(bashunit::console_results::print_failed_test \
    "Assert directory exists should not work with files" "$a_file" "to be a directory, but it is not")" \
    "$(assert_directory_exists "$a_file")"
}

function test_successful_assert_directory_not_exists() {
  local a_directory="a_random_directory_that_will_not_exist"

  assert_empty "$(assert_directory_not_exists "$a_directory")"
}

function test_unsuccessful_assert_directory_not_exists() {
  local a_directory="$(bashunit::current_dir)"

  assert_same "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert directory not exists" "$a_directory" "to not exist, but it does")" \
    "$(assert_directory_not_exists "$a_directory")"
}

function test_successful_assert_is_directory() {
  local a_directory="$(bashunit::current_dir)"

  assert_empty "$(assert_is_directory "$a_directory")"
}

function test_unsuccessful_assert_is_directory() {
  local a_directory="a_random_directory_that_will_not_exist"

  assert_same "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert is directory" "$a_directory" "to be a directory, but it does not exist")" \
    "$(assert_is_directory "$a_directory")"
}

function test_unsuccessful_assert_is_directory_when_a_file_is_given() {
  local a_file="$(bashunit::current_dir)/$(bashunit::current_filename)"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert is directory when a file is given" "$a_file" "to be a directory, but it is not")" \
    "$(assert_is_directory "$a_file")"
}

function test_successful_assert_is_directory_empty() {
  local a_directory=$(mktemp -d)

  assert_empty "$(assert_is_directory_empty "$a_directory")"
}

function test_unsuccessful_assert_is_directory_empty() {
  local a_directory="$(bashunit::current_dir)"

  assert_same "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert is directory empty" "$a_directory" "to be empty, but it is not")" \
    "$(assert_is_directory_empty "$a_directory")"
}

function test_successful_assert_is_directory_not_empty() {
  local a_directory="$(bashunit::current_dir)"

  assert_empty "$(assert_is_directory_not_empty "$a_directory")"
}

function test_unsuccessful_assert_is_directory_not_empty() {
  local a_directory=$(mktemp -d)

  assert_same "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert is directory not empty" "$a_directory" "to not be empty, but it is")" \
    "$(assert_is_directory_not_empty "$a_directory")"
}

function test_successful_assert_is_directory_readable() {
  local a_directory=$(mktemp -d)

  assert_empty "$(assert_is_directory_readable "$a_directory")"
}

function test_unsuccessful_assert_is_directory_readable_when_a_file_is_given() {
  local a_file="$(bashunit::current_dir)/$(bashunit::current_filename)"

  assert_same \
    "$(bashunit::console_results::print_failed_test "Unsuccessful assert is directory readable when a file is given" \
    "$a_file" "to be readable, but it is not a directory")" \
    "$(assert_is_directory_readable "$a_file")"
}

function test_unsuccessful_assert_is_directory_readable_without_execution_permission() {
  if [[ "$_BASHUNIT_OS" == "Windows" || $_BASHUNIT_DISTRO = "Alpine" ]]; then
    bashunit::skip "directory permissions are not supported on this platform"
    return
  fi

  if [[ $EUID -eq 0 ]]; then
    bashunit::skip "running as root"
    return
  fi

  local a_directory=$(mktemp -d)
  chmod a-x "$a_directory"

  assert_same "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert is directory readable without execution permission" \
    "$a_directory" "to be readable, but it is not")" \
    "$(assert_is_directory_readable "$a_directory")"
}

function test_unsuccessful_assert_is_directory_readable_without_read_permission() {
  if [[ "$_BASHUNIT_OS" == "Windows" || $_BASHUNIT_DISTRO = "Alpine" ]]; then
    bashunit::skip "directory permissions are not supported on this platform"
    return
  fi

  if [[ $EUID -eq 0 ]]; then
    bashunit::skip "running as root"
    return
  fi

  local a_directory=$(mktemp -d)
  chmod a-r "$a_directory"

  assert_same "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert is directory readable without read permission" \
    "$a_directory" "to be readable, but it is not")" \
    "$(assert_is_directory_readable "$a_directory")"
}

function test_successful_assert_is_directory_not_readable_without_read_permission() {
  if [[ "$_BASHUNIT_OS" == "Windows" || $_BASHUNIT_DISTRO = "Alpine" ]]; then
    bashunit::skip "directory permissions are not supported on this platform"
    return
  fi

  if [[ $EUID -eq 0 ]]; then
    bashunit::skip "running as root"
    return
  fi

  local a_directory=$(mktemp -d)
  chmod a-r "$a_directory"

  assert_empty "$(assert_is_directory_not_readable "$a_directory")"
}

function test_successful_assert_is_directory_not_readable_without_execution_permission() {
  if [[ "$_BASHUNIT_OS" == "Windows" || $_BASHUNIT_DISTRO = "Alpine" ]]; then
    bashunit::skip "directory permissions are not supported on this platform"
    return
  fi

  if [[ $EUID -eq 0 ]]; then
    bashunit::skip "running as root"
    return
  fi

  local a_directory=$(mktemp -d)
  chmod a-x "$a_directory"

  assert_empty "$(assert_is_directory_not_readable "$a_directory")"
}

function test_unsuccessful_assert_is_directory_not_readable() {
  local a_directory=$(mktemp -d)

  assert_same "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert is directory not readable" "$a_directory" "to not be readable, but it is")" \
    "$(assert_is_directory_not_readable "$a_directory")"
}

function test_successful_assert_is_directory_writable() {
  local a_directory=$(mktemp -d)

  assert_empty "$(assert_is_directory_writable "$a_directory")"
}

function test_unsuccessful_assert_is_directory_writable() {
  if [[ "$_BASHUNIT_OS" == "Windows" || $_BASHUNIT_DISTRO = "Alpine" ]]; then
    bashunit::skip "directory permissions are not supported on this platform"
    return
  fi

  if [[ $EUID -eq 0 ]]; then
    bashunit::skip "running as root"
    return
  fi

  local a_directory=$(mktemp -d)
  chmod a-w "$a_directory"

  assert_same "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert is directory writable" "$a_directory" "to be writable, but it is not")" \
    "$(assert_is_directory_writable "$a_directory")"
}

function test_unsuccessful_assert_is_directory_writable_when_a_file_is_given() {
  local a_file="$(bashunit::current_dir)/$(bashunit::current_filename)"

  assert_same \
    "$(bashunit::console_results::print_failed_test "Unsuccessful assert is directory writable when a file is given" \
    "$a_file" "to be writable, but it is not a directory")" \
    "$(assert_is_directory_writable "$a_file")"
}

function test_successful_assert_is_directory_not_writable() {
  if [[ "$_BASHUNIT_OS" == "Windows" || $_BASHUNIT_DISTRO = "Alpine" ]]; then
    bashunit::skip "directory permissions are not supported on this platform"
    return
  fi

  if [[ $EUID -eq 0 ]]; then
    bashunit::skip "running as root"
    return
  fi

  local a_directory=$(mktemp -d)
  chmod a-w "$a_directory"

  assert_empty "$(assert_is_directory_not_writable "$a_directory")"
}

function test_unsuccessful_assert_is_directory_not_writable() {
  local a_directory=$(mktemp -d)

  assert_same "$(bashunit::console_results::print_failed_test "Unsuccessful assert is directory not writable" \
    "$a_directory" "to not be writable, but it is")" \
    "$(assert_is_directory_not_writable "$a_directory")"
}

# @data_provider provide_assertions_about_a_folder
function test_a_path_without_a_folder_fails_and_says_why() {
  local dir
  dir="$(bashunit::temp_dir)"
  : >"$dir/file"

  assert_assertion_fails_with "$2, but it does not exist" "$1" "$dir/missing"
  assert_assertion_fails_with "$2, but it is not a directory" "$1" "$dir/file"
}

function provide_assertions_about_a_folder() {
  bashunit::data_set assert_is_directory_empty "to be empty"
  bashunit::data_set assert_is_directory_not_empty "to not be empty"
  bashunit::data_set assert_is_directory_readable "to be readable"
  bashunit::data_set assert_is_directory_not_readable "to not be readable"
  bashunit::data_set assert_is_directory_writable "to be writable"
  bashunit::data_set assert_is_directory_not_writable "to not be writable"
}
