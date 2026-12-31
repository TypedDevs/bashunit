#!/usr/bin/env bash

# shellcheck disable=SC2155

# --- cleanup_run_output_dir ---------------------------------------------------

function test_cleanup_run_output_dir_removes_the_run_dir() {
  local base
  base="$(bashunit::temp_dir)/bashunit/run/OSX/testrun1"
  mkdir -p "$base"
  touch "$base/failures"

  local out
  out=$(
    _BASHUNIT_RUN_OUTPUT_DIR="$base"
    bashunit::env::cleanup_run_output_dir
    [ ! -d "$base" ] && echo "removed"
  )

  assert_same "removed" "$out"
}

# The run directory is "<tmp>/bashunit/run/<os>/<random token>", and the guard
# only required "/bashunit/run/" to appear somewhere in the path -- so the
# per-OS parent passed it. A run whose token came out empty would therefore
# point at that parent and delete every *concurrent* run's scratch directory on
# the machine, not just its own (#1165).
function test_cleanup_run_output_dir_refuses_the_shared_per_os_parent() {
  local base sibling
  base="$(bashunit::temp_dir)/bashunit/run/OSX"
  sibling="$base/another_run"
  mkdir -p "$sibling"
  touch "$sibling/failures"

  local status=0
  (
    _BASHUNIT_RUN_OUTPUT_DIR="$base"
    bashunit::env::cleanup_run_output_dir >/dev/null 2>&1
  ) || status=$?

  assert_same 1 "$status"
  assert_file_exists "$sibling/failures"
}

# Same path with a trailing slash, which is what an empty token actually
# produces: "<tmp>/bashunit/run/OSX/" .
function test_cleanup_run_output_dir_refuses_an_empty_token() {
  local base sibling
  base="$(bashunit::temp_dir)/bashunit/run/OSX"
  sibling="$base/another_run"
  mkdir -p "$sibling"
  touch "$sibling/failures"

  local status=0
  (
    _BASHUNIT_RUN_OUTPUT_DIR="$base/"
    bashunit::env::cleanup_run_output_dir >/dev/null 2>&1
  ) || status=$?

  assert_same 1 "$status"
  assert_file_exists "$sibling/failures"
}


function test_cleanup_run_output_dir_refuses_paths_outside_the_run_tree() {
  local dir
  dir="$(bashunit::temp_dir)/precious_data"
  mkdir -p "$dir"
  touch "$dir/keep"

  local status=0
  (
    _BASHUNIT_RUN_OUTPUT_DIR="$dir"
    bashunit::env::cleanup_run_output_dir >/dev/null 2>&1
  ) || status=$?

  assert_same 1 "$status"
  assert_file_exists "$dir/keep"
}

# --- create_scratch_dirs ------------------------------------------------------

function test_create_scratch_dirs_creates_both_directories() {
  local base
  base="$(bashunit::temp_dir)"

  bashunit::env::create_scratch_dirs "$base/run/OSX/abc123" "$base/tmp"

  assert_directory_exists "$base/run/OSX/abc123"
  assert_directory_exists "$base/tmp"
}

function test_create_scratch_dirs_is_idempotent() {
  local base
  base="$(bashunit::temp_dir)"
  bashunit::env::create_scratch_dirs "$base/run/OSX/abc123" "$base/tmp"

  local status=0
  bashunit::env::create_scratch_dirs "$base/run/OSX/abc123" "$base/tmp" || status=$?

  assert_same 0 "$status"
}

function test_create_scratch_dirs_fails_loudly_when_a_directory_cannot_be_created() {
  local base
  base="$(bashunit::temp_dir)"
  # A regular file in the middle of the path makes `mkdir -p` fail on every
  # platform, without relying on permission bits (faked on Git Bash).
  printf 'not a directory\n' >"$base/blocker"

  local status=0
  local output
  output="$(bashunit::env::create_scratch_dirs "$base/blocker/run" "$base/tmp" 2>&1)" || status=$?

  assert_same 1 "$status"
  assert_contains "cannot create the scratch directory" "$output"
  assert_contains "$base/blocker/run" "$output"
}

# --- secure_temp_root ---------------------------------------------------------

function test_secure_temp_root_creates_a_private_directory() {
  local root
  root="$(bashunit::temp_dir)/root"

  bashunit::env::secure_temp_root "$root"

  assert_directory_exists "$root"
  if ! bashunit::check_os::is_windows; then
    assert_file_permissions 700 "$root"
  fi
}

function test_secure_temp_root_accepts_an_existing_directory_of_the_user() {
  local root
  root="$(bashunit::temp_dir)/root"
  # With umask 002, the default of many Linux users, others could write to it.
  mkdir -m 755 "$root"

  local status=0
  bashunit::env::secure_temp_root "$root" || status=$?

  assert_same 0 "$status"
}

function test_secure_temp_root_refuses_a_symbolic_link() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "ln -s copies instead of linking on Git Bash" && return
  fi
  local base
  base="$(bashunit::temp_dir)"
  mkdir "$base/elsewhere"
  ln -s "$base/elsewhere" "$base/root"

  local status=0 output
  output="$(bashunit::env::secure_temp_root "$base/root" 2>&1)" || status=$?

  assert_same 1 "$status"
  assert_contains "refusing to use the scratch directory" "$output"
  assert_contains "$base/root" "$output"
}

function test_secure_temp_root_refuses_a_regular_file() {
  local base
  base="$(bashunit::temp_dir)"
  printf 'not a directory\n' >"$base/root"

  local status=0 output
  output="$(bashunit::env::secure_temp_root "$base/root" 2>&1)" || status=$?

  assert_same 1 "$status"
  assert_contains "refusing to use the scratch directory" "$output"
}

function test_secure_temp_root_refuses_a_directory_owned_by_another_user() {
  if bashunit::check_os::is_windows || [ "$EUID" -eq 0 ]; then
    bashunit::skip "needs a directory owned by another account" && return
  fi

  local status=0 output
  output="$(bashunit::env::secure_temp_root /usr 2>&1)" || status=$?

  assert_same 1 "$status"
  assert_contains "refusing to use the scratch directory /usr" "$output"
}

function test_secure_temp_root_reports_a_directory_it_cannot_create() {
  local base
  base="$(bashunit::temp_dir)"

  local status=0 output
  output="$(bashunit::env::secure_temp_root "$base/missing/root" 2>&1)" || status=$?

  assert_same 1 "$status"
  assert_contains "cannot create the scratch directory: $base/missing/root" "$output"
}

function test_default_temp_root_is_per_user_without_tmpdir() {
  TMPDIR='' bashunit::env::default_temp_root
  assert_same "/tmp/bashunit-$EUID" "$_BASHUNIT_ENV_TEMP_ROOT_OUT"
}

function test_default_temp_root_is_per_user_in_tmpdir() {
  TMPDIR=/some/where bashunit::env::default_temp_root
  assert_same "/some/where/bashunit-$EUID" "$_BASHUNIT_ENV_TEMP_ROOT_OUT"
}

# Versions before 0.54.0 create "bashunit" in TMPDIR with the umask of the user.
function test_a_scratch_directory_of_an_older_version_does_not_stop_the_run() {
  local base mode status
  base="$(bashunit::temp_dir)"
  printf '%s\n' 'function test_old_scratch() { assert_file_exists "$(bashunit::temp_file)"; }' >"$base/check_test.sh"

  for mode in 755 775 777; do
    mkdir -p "$base/$mode/bashunit"
    chmod "$mode" "$base/$mode/bashunit"
    status=0
    TMPDIR="$base/$mode" bash ./bashunit --skip-env-file "$base/check_test.sh" >/dev/null 2>&1 || status=$?

    assert_same "$mode: 0" "$mode: $status"
    assert_empty "$(ls -A "$base/$mode/bashunit")"
  done
}

function test_a_missing_tmpdir_is_created() {
  local base status=0
  base="$(bashunit::temp_dir)"
  printf '%s\n' 'function test_new_tmpdir() { assert_file_exists "$(bashunit::temp_file)"; }' >"$base/check_test.sh"

  TMPDIR="$base/not/there" bash ./bashunit --skip-env-file "$base/check_test.sh" >/dev/null 2>&1 || status=$?

  assert_same 0 "$status"
  assert_directory_exists "$base/not/there/bashunit-$EUID"
}

function test_scratch_files_stay_private_when_others_can_enter_the_root() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Git Bash does not enforce Unix permissions" && return
  fi
  local base root
  base="$(bashunit::temp_dir)"
  root="$base/bashunit-$EUID"
  mkdir "$root"
  chmod 755 "$root"

  (umask 000 && TMPDIR="$base" bash ./bashunit --version >/dev/null)

  assert_same "drwx------" "$(command ls -ld "$root/bashunit" | cut -c1-10)"
}

function test_secure_temp_root_refuses_writable_existing_roots_with_linked_children() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Git Bash does not enforce Unix permissions" && return
  fi
  local base mode status output
  base="$(bashunit::temp_dir)"
  mkdir "$base/elsewhere"
  printf '%s\n' 'function test_scratch_redirect_1471() { bashunit::temp_file; }' >"$base/check_test.sh"

  for mode in 775 777; do
    mkdir -p "$base/$mode/bashunit-$EUID"
    chmod "$mode" "$base/$mode/bashunit-$EUID"
    ln -s "$base/elsewhere" "$base/$mode/bashunit-$EUID/bashunit"
    status=0
    output="$(TMPDIR="$base/$mode" bash ./bashunit "$base/check_test.sh" 2>&1)" || status=$?

    assert_same 1 "$status"
    assert_contains 'refusing to use the scratch directory' "$output"
    assert_empty "$(ls -A "$base/elsewhere")"
  done
}

function test_the_command_of_an_exit_trap_runs_only_in_the_shell_that_set_it() {
  local output
  output="$(
    bashunit::env::own_exit_trap
    (bashunit::env::on_own_exit echo "in a child")
    bashunit::env::on_own_exit echo "in the shell itself"
  )"

  assert_same "in the shell itself" "$output"
}

# @data_provider provide_tmpdirs
function test_the_temp_root_does_not_depend_on_the_current_folder() {
  TMPDIR=$1 bashunit::env::default_temp_root

  assert_same "$2/bashunit-${EUID:-0}" "$_BASHUNIT_ENV_TEMP_ROOT_OUT"
}

function provide_tmpdirs() {
  bashunit::data_set "/var/tmp" "/var/tmp"
  bashunit::data_set "/var/tmp/" "/var/tmp"
  bashunit::data_set "/" ""
  bashunit::data_set "relative/tmp" "$PWD/relative/tmp"
  bashunit::data_set "C:/Temp" "C:/Temp"
}

# On macOS, each single try fails now and then while other processes look for theirs.
function test_an_open_descriptor_is_found_while_other_processes_look_for_theirs() {
  local worker i n wrong=0 stop
  stop="$(bashunit::temp_dir)/stop"
  for worker in 1 2 3 4; do
    for ((n = 0; n < 100000; n++)); do
      [ -e "/dev/fd/$worker" ] || [ ! -f "$stop" ] || break
    done &
  done

  for ((i = 0; i < 2000; i++)); do
    bashunit::env::test_fd /dev/fd/1 -ef /dev/fd/1 || wrong=$((wrong + 1))
  done
  : >"$stop"
  wait

  assert_same 0 "$wrong"
}

function test_a_closed_descriptor_is_not_found() {
  local status=0

  bashunit::env::test_fd -e /dev/fd/59 || status=$?

  assert_same 1 "$status"
}

# Arguments: $@ - the programs in PATH
function _require_programs_with() {
  local dir name
  dir="$(bashunit::temp_dir)"
  for name in "$@"; do
    printf '#!/bin/sh\n' >"$dir/$name"
  done
  chmod +x "$dir"/*
  (PATH=$dir && bashunit::env::require_programs)
}

function test_require_programs_names_all_that_are_missing() {
  local status=0 output
  output=$(_require_programs_with cat grep 2>&1) || status=$?

  assert_same 1 "$status"
  assert_same "bashunit: cannot find these programs in PATH: mktemp awk base64" "$output"
}

# @data_provider provide_base64_programs
function test_require_programs_says_nothing_when_all_are_there() {
  local status=0 output
  output=$(_require_programs_with cat grep mktemp awk "$1" 2>&1) || status=$?

  assert_same 0 "$status"
  assert_empty "$output"
}

function provide_base64_programs() {
  bashunit::data_set base64
  bashunit::data_set openssl
}
