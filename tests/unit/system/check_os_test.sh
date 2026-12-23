#!/usr/bin/env bash

function test_default_os() {
  bashunit::mock uname echo "bogus OS"

  bashunit::check_os::init
  assert_equals "Unknown" "$_BASHUNIT_OS"
}

function test_detect_linux_os() {
  bashunit::mock uname echo "Linux"
  bashunit::mock grep mock_non_existing_fn

  bashunit::check_os::init
  assert_equals "Linux" "$_BASHUNIT_OS"
}

function test_detect_alpine_linux_os() {
  bashunit::mock uname echo "Linux"
  bashunit::mock bashunit::check_os::is_ubuntu mock_false
  bashunit::mock bashunit::check_os::is_alpine mock_true
  bashunit::check_os::init

  assert_equals "Linux" "$_BASHUNIT_OS"
  assert_equals "Alpine" "$_BASHUNIT_DISTRO"
}

function test_detect_alpine_os_file() {
  bashunit::mock uname echo "Linux"
  bashunit::mock bashunit::check_os::is_ubuntu mock_false
  bashunit::mock bashunit::check_os::is_alpine mock_true

  assert_successful_code "$(bashunit::check_os::is_alpine)"
}

function test_detect_osx_os() {
  bashunit::mock uname echo "Darwin"

  bashunit::check_os::init
  assert_equals "OSX" "$_BASHUNIT_OS"
}

# @data_provider window_linux_variations
function test_detect_windows_os() {
  local windows_linux="$1"
  bashunit::mock uname echo "$windows_linux"

  bashunit::check_os::init
  assert_equals "Windows" "$_BASHUNIT_OS"
}

function window_linux_variations() {
  bashunit::data_set "MINGW"
  bashunit::data_set "junkMINGWjunk"
  bashunit::data_set "MSYS_NT-10.0"
  bashunit::data_set "junkMSYSjunk"
  bashunit::data_set "CYGWIN_NT-10.0"
  bashunit::data_set "junkCYGWINjunk"
}

function test_alpine_is_busybox() {

  bashunit::mock uname echo "Linux"
  bashunit::mock bashunit::check_os::is_ubuntu mock_false
  bashunit::mock bashunit::check_os::is_alpine mock_true
  bashunit::check_os::init
  assert_successful_code "$(bashunit::check_os::is_alpine)"
  assert_successful_code "$(bashunit::check_os::is_busybox)"
}

function test_not_alpine_is_not_busybox() {

  bashunit::mock uname echo "Linux"
  bashunit::mock bashunit::check_os::is_ubuntu mock_true
  bashunit::mock bashunit::check_os::is_alpine mock_false
  bashunit::check_os::init
  assert_general_error "$(bashunit::check_os::is_alpine)"
  assert_general_error "$(bashunit::check_os::is_busybox)"
}

function test_module_load_detects_os_with_a_single_uname_call() {
  bashunit::spy uname

  # Resolve src relative to this test file, not the running binary:
  # under `build.sh --verify` the built bashunit lives in a folder
  # without src/, and sourcing through $BASHUNIT_ROOT_DIR crashed
  # the whole verification run (silently, until #834 gated it).
  source "$(dirname "${BASH_SOURCE[0]}")/../../../src/system/check_os.sh"

  assert_have_been_called_times 1 uname
}

function test_nproc_uses_nproc_when_available() {
  bashunit::mock nproc echo "8"

  assert_same "8" "$(bashunit::check_os::nproc)"
}

function test_nproc_falls_back_to_sysctl_when_nproc_unavailable() {
  bashunit::mock nproc mock_false
  bashunit::mock sysctl echo "6"

  assert_same "6" "$(bashunit::check_os::nproc)"
}

function test_nproc_defaults_to_four_when_no_detector_available() {
  bashunit::mock nproc mock_false
  bashunit::mock sysctl mock_false
  bashunit::mock getconf mock_false

  assert_same "4" "$(bashunit::check_os::nproc)"
}

function test_nproc_defaults_to_four_when_output_is_not_numeric() {
  bashunit::mock nproc echo "not-a-number"
  bashunit::mock sysctl mock_false
  bashunit::mock getconf mock_false

  assert_same "4" "$(bashunit::check_os::nproc)"
}

function test_child_processes_get_no_functions_of_bashunit() {
  assert_empty "$(bash -c 'compgen -A function bashunit::')"
  assert_same "ok" "$(POSIXLY_CORRECT=1 bash -c 'echo ok' 2>&1)"
}
