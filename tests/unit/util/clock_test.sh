#!/usr/bin/env bash

__ORIGINAL_OS=""

function set_up_before_script() {
  __ORIGINAL_OS=$_BASHUNIT_OS
}

function set_up() {
  _BASHUNIT_CLOCK_NOW_IMPL=""
  # A double stands for its program, also on a system without it.
  # shellcheck disable=SC2329 # The clock calls it.
  function bashunit::dependencies::has() { return 0; }
}

# The clock looks for the path of a program, so that it does not take a double. Here, it
# has to take them.
function bashunit::clock::_find_program() {
  echo "$1"
}

function tear_down_after_script() {
  export _BASHUNIT_OS=$__ORIGINAL_OS
}

function mock_non_existing_fn() {
  return 127
}

function mock_date_seconds() {
  if [[ "$1" == "+%s%N" ]]; then
    echo "unsupportedN"
  else
    echo "1727768951"
  fi
}

function test_the_clock_does_not_use_a_double_of_a_program() {
  local name path
  for name in date awk; do
    path=$(
      # shellcheck source=/dev/null
      source src/util/clock.sh
      bashunit::mock "$name" echo doubled
      bashunit::clock::_find_program "$name"
    )
    assert_matches "^/.*/$name(\.exe)?$" "$path"
  done
}

function test_now_with_perl() {
  bashunit::mock bashunit::clock::shell_time mock_non_existing_fn
  bashunit::mock date mock_non_existing_fn
  bashunit::mock perl <<<"1720705883457"
  bashunit::mock bashunit::dependencies::has_python mock_false
  bashunit::mock bashunit::dependencies::has_node mock_false

  assert_same "1720705883457" "$(bashunit::clock::now)"
}

function test_now_on_linux_unknown() {
  mock_unknown_linux_os
  bashunit::mock bashunit::clock::shell_time mock_non_existing_fn
  bashunit::mock perl mock_non_existing_fn
  bashunit::mock date <<<"1720705883457000000"
  bashunit::mock bashunit::dependencies::has_python mock_false
  bashunit::mock bashunit::dependencies::has_node mock_false

  assert_same "1720705883457000000" "$(bashunit::clock::now)"
}

# The date of BusyBox leaves out %N and prints only the seconds.
function test_now_does_not_take_seconds_for_nanoseconds() {
  mock_unknown_linux_os
  bashunit::mock bashunit::clock::shell_time mock_non_existing_fn
  bashunit::mock perl mock_non_existing_fn
  bashunit::mock bashunit::dependencies::has_python mock_false
  bashunit::mock bashunit::dependencies::has_node mock_false
  bashunit::mock date <<<"1727768951"

  assert_same "1727768951000000000" "$(bashunit::clock::now)"
}

function test_now_on_linux_alpine() {
  mock_alpine_os
  bashunit::mock bashunit::clock::shell_time mock_non_existing_fn
  bashunit::mock perl <<<"1720705883457"
  bashunit::mock bashunit::dependencies::has_python mock_false
  bashunit::mock bashunit::dependencies::has_node mock_false

  assert_same "1720705883457" "$(bashunit::clock::now)"
}

function test_now_on_windows_without_with_powershell() {
  mock_windows_os
  bashunit::mock bashunit::dependencies::has_perl mock_false
  bashunit::mock bashunit::dependencies::has_powershell mock_true
  bashunit::mock powershell <<<"1727768183281580800"
  bashunit::mock bashunit::clock::shell_time mock_non_existing_fn
  bashunit::mock bashunit::dependencies::has_python mock_false
  bashunit::mock bashunit::dependencies::has_node mock_false
  bashunit::mock date mock_non_existing_fn

  assert_same "1727768183281580800" "$(bashunit::clock::now)"
}

function test_now_on_windows_without_without_powershell() {
  mock_windows_os
  bashunit::mock bashunit::dependencies::has_perl mock_false
  bashunit::mock bashunit::dependencies::has_powershell mock_false
  bashunit::mock bashunit::clock::shell_time mock_non_existing_fn
  bashunit::mock bashunit::dependencies::has_python mock_false
  bashunit::mock bashunit::dependencies::has_node mock_false
  bashunit::mock date <<<"1727768951"

  assert_same "1727768951000000000" "$(bashunit::clock::now)"
}

function test_now_with_date_seconds_fallback() {
  mock_unknown_linux_os
  bashunit::mock perl mock_non_existing_fn
  bashunit::mock bashunit::dependencies::has_python mock_false
  bashunit::mock bashunit::dependencies::has_node mock_false
  bashunit::mock bashunit::clock::shell_time mock_non_existing_fn
  bashunit::mock date 'mock_date_seconds "$@"'

  assert_same "1727768951000000000" "$(bashunit::clock::now)"
}

# The date of newer versions of macOS knows %N, and starts in a third of the time of perl.
function test_now_on_macos_takes_its_date_when_that_has_nanoseconds() {
  mock_macos
  bashunit::mock bashunit::clock::shell_time mock_non_existing_fn
  bashunit::mock perl <<<"1720705883000000001"
  bashunit::mock date <<<"1720705883457000000"

  assert_same "1720705883457000000" "$(bashunit::clock::now)"
}

function test_now_on_macos_takes_perl_when_its_date_has_no_nanoseconds() {
  mock_macos
  bashunit::mock bashunit::clock::shell_time mock_non_existing_fn
  bashunit::mock perl <<<"1720705883457000000"
  bashunit::mock date <<<"1720705883N"

  assert_same "1720705883457000000" "$(bashunit::clock::now)"
}

function test_now_on_osx_without_perl() {
  if bashunit::check_os::is_windows; then
    bashunit::skip && return
  fi

  mock_macos
  bashunit::mock bashunit::dependencies::has_perl mock_false
  local EPOCHREALTIME="1727708708.326957"
  bashunit::mock bashunit::dependencies::has_python mock_false
  bashunit::mock bashunit::dependencies::has_node mock_false

  assert_same "1727708708326957000" "$(bashunit::clock::now)"
}

function test_now_to_slot_shell_branch_computes_from_epochrealtime() {
  local EPOCHREALTIME="1727708708.326957"

  bashunit::clock::now_to_slot

  assert_same "1727708708326957000" "$_BASHUNIT_CLOCK_NOW_OUT"
}

function test_now_to_slot_date_seconds_branch() {
  mock_unknown_linux_os
  bashunit::mock perl mock_non_existing_fn
  bashunit::mock bashunit::dependencies::has_python mock_false
  bashunit::mock bashunit::dependencies::has_node mock_false
  bashunit::mock bashunit::clock::shell_time mock_non_existing_fn
  bashunit::mock date 'mock_date_seconds "$@"'

  bashunit::clock::now_to_slot

  assert_same "1727768951000000000" "$_BASHUNIT_CLOCK_NOW_OUT"
}

function test_runtime_in_milliseconds_when_not_empty_time() {
  # Nanoseconds, and an end after the start. It used to mock perl with
  # 1720705883457 -- milliseconds -- against the real run's nanosecond start,
  # so the subtraction was hugely negative and the assertion only held because
  # `bc` will happily return a negative number for an elapsed time (#1271).
  _BASHUNIT_CLOCK_NOW_IMPL="perl"
  _BASHUNIT_CLOCK_PROGRAM="perl"
  _BASHUNIT_START_TIME=1720705883457000000
  bashunit::mock perl <<<"1720705884457000000"
  bashunit::mock bashunit::dependencies::has_python mock_false
  bashunit::mock bashunit::dependencies::has_node mock_false

  assert_same "1000" "$(bashunit::clock::total_runtime_in_milliseconds)"
}

# The shape the old fixture accidentally produced: a clock read that comes back
# smaller than the start. It cannot happen to a real run, and printing it as a
# negative duration ("Time taken: -1786882432081ms", seen when the clock's fork
# failed under a descriptor limit) says less than admitting the measurement is
# no good.
function test_runtime_in_milliseconds_is_empty_when_the_clock_goes_backwards() {
  _BASHUNIT_CLOCK_NOW_IMPL="perl"
  _BASHUNIT_CLOCK_PROGRAM="perl"
  _BASHUNIT_START_TIME=1720705884457000000
  bashunit::mock perl <<<"1720705883457000000"
  bashunit::mock bashunit::dependencies::has_python mock_false
  bashunit::mock bashunit::dependencies::has_node mock_false

  assert_empty "$(bashunit::clock::total_runtime_in_milliseconds)"
}

function test_now_prefers_shell_time_over_perl() {
  local EPOCHREALTIME="1234.567890"
  bashunit::mock perl <<<"999999999999"
  bashunit::mock bashunit::dependencies::has_python mock_false
  bashunit::mock bashunit::dependencies::has_node mock_false

  assert_same "1234567890000" "$(bashunit::clock::now)"
}

function test_now_handles_shell_time_with_comma_decimal_separator() {
  local EPOCHREALTIME="1234,567890"

  assert_same "1234567890000" "$(bashunit::clock::now)"
}

function test_now_prefers_python_over_node() {
  bashunit::mock bashunit::clock::shell_time mock_non_existing_fn
  bashunit::mock date mock_non_existing_fn
  bashunit::mock perl mock_non_existing_fn
  bashunit::mock bashunit::dependencies::has_python mock_true
  bashunit::mock python <<<"777777777777"
  bashunit::mock bashunit::dependencies::has_node mock_true
  bashunit::mock node <<<"888888888888"

  assert_same "777777777777" "$(bashunit::clock::now)"
}

function test_runtime_in_milliseconds_when_empty_time() {
  mock_macos
  bashunit::mock perl mock_non_existing_fn
  bashunit::mock bashunit::clock::shell_time mock_non_existing_fn
  bashunit::mock bashunit::dependencies::has_python mock_false
  bashunit::mock bashunit::dependencies::has_node mock_false
  bashunit::mock date mock_non_existing_fn

  assert_empty "$(bashunit::clock::total_runtime_in_milliseconds)"
}

function test_clock_is_expensive_true_for_interpreter_impls() {
  local impl result=""
  for impl in perl python node powershell; do
    _BASHUNIT_CLOCK_NOW_IMPL="$impl"
    if bashunit::clock::is_expensive; then
      result="$result $impl:yes"
    else
      result="$result $impl:no"
    fi
  done
  assert_same " perl:yes python:yes node:yes powershell:yes" "$result"
}

# A process costs several times as much there as on Linux.
function test_clock_is_expensive_for_the_date_of_macos() {
  _BASHUNIT_CLOCK_NOW_IMPL="date"
  mock_macos

  assert_successful_code "$(bashunit::clock::is_expensive)"
}

function test_clock_is_expensive_false_for_native_impls() {
  mock_unknown_linux_os
  local impl result=""
  for impl in shell date date-seconds; do
    _BASHUNIT_CLOCK_NOW_IMPL="$impl"
    if bashunit::clock::is_expensive; then
      result="$result $impl:yes"
    else
      result="$result $impl:no"
    fi
  done
  assert_same " shell:no date:no date-seconds:no" "$result"
}

# Resolving the clock implementation writes _BASHUNIT_CLOCK_NOW_IMPL, and the
# whole point is that it survives into the caller. `init` used to resolve it
# inside `$( )`, so the assignment died with that subshell and the main shell
# was left empty. Under --parallel every worker then re-probed, and on a shell
# without EPOCHREALTIME the probe forks `perl`: 502 execs for a 500-test file
# against 2 (#1353).
function test_clock_init_resolves_the_impl_in_the_calling_shell() {
  local saved_impl=${_BASHUNIT_CLOCK_NOW_IMPL:-}
  local saved_start=${_BASHUNIT_START_TIME:-}
  _BASHUNIT_CLOCK_NOW_IMPL=""

  bashunit::clock::init

  local resolved=$_BASHUNIT_CLOCK_NOW_IMPL

  _BASHUNIT_CLOCK_NOW_IMPL=$saved_impl
  _BASHUNIT_START_TIME=$saved_start

  assert_not_empty "$resolved"
}

# is_expensive answers a property of the resolved impl, and is asked once per
# test through BASHUNIT_SHOW_EXECUTION_TIME=auto. With the impl already
# resolved it must be a variable read, not another probe.
function test_is_expensive_does_not_reprobe_a_resolved_impl() {
  local saved_impl=${_BASHUNIT_CLOCK_NOW_IMPL:-}
  bashunit::clock::now_to_slot

  local before=$_BASHUNIT_CLOCK_NOW_IMPL
  bashunit::clock::is_expensive || true
  local after=$_BASHUNIT_CLOCK_NOW_IMPL

  _BASHUNIT_CLOCK_NOW_IMPL=$saved_impl

  assert_not_empty "$before"
  assert_same "$before" "$after"
}
