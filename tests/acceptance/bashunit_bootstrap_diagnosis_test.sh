#!/usr/bin/env bash
# shellcheck disable=SC2317

set -euo pipefail

# `-e/--env/--boot` reported "cannot read the bootstrap file" for four
# different causes and it was true of one: a directory *is* readable -- the
# check that rejects it is -f, not -r -- a missing path is not there at all,
# and /dev/null is readable but not a regular file (#1262).

BASHUNIT_PATH="$PWD/bashunit"

function set_up() {
  TMP_DIR=$(mktemp -d)
}

function tear_down() {
  rm -rf "$TMP_DIR"
}

# One message covered three different causes, and was true of only one: a
# directory *is* readable -- the check that rejects it is -f, not -r -- and for
# a missing path "cannot read" understates "is not there" (#1262).
function test_a_bootstrap_that_does_not_exist_says_so() {
  pushd "$TMP_DIR" >/dev/null
  printf 'function test_ok() { assert_same 1 1; }\n' >t_test.sh

  local output
  output=$("$BASHUNIT_PATH" --no-parallel --env nope.sh t_test.sh 2>&1) || true
  popd >/dev/null

  assert_contains "does not exist" "$output"
}

function test_a_bootstrap_that_is_a_directory_says_so() {
  pushd "$TMP_DIR" >/dev/null
  mkdir -p boot_dir
  printf 'function test_ok() { assert_same 1 1; }\n' >t_test.sh

  local output
  output=$("$BASHUNIT_PATH" --no-parallel --env boot_dir t_test.sh 2>&1) || true
  popd >/dev/null

  assert_contains "is a directory" "$output"
}

function test_a_bootstrap_setting_that_does_not_exist_fails_the_run() {
  pushd "$TMP_DIR" >/dev/null
  printf 'function test_ok() { assert_same 1 1; }\n' >t_test.sh
  printf 'function bench_ok() { :; }\n' >t_bench.sh

  local output bench_output ec=0 bench_ec=0
  output=$(BASHUNIT_BOOTSTRAP=typo.sh "$BASHUNIT_PATH" t_test.sh 2>&1) || ec=$?
  bench_output=$(BASHUNIT_BOOTSTRAP=typo.sh "$BASHUNIT_PATH" bench t_bench.sh 2>&1) || bench_ec=$?
  popd >/dev/null

  assert_same 1 "$ec"
  assert_contains "Error: the bootstrap file does not exist: 'typo.sh'." "$output"
  assert_contains "The path comes from BASHUNIT_BOOTSTRAP." "$output"
  assert_same 1 "$bench_ec"
  assert_contains "Error: the bootstrap file does not exist: 'typo.sh'." "$bench_output"
}

function test_a_bootstrap_setting_that_does_not_exist_is_in_the_json_output() {
  pushd "$TMP_DIR" >/dev/null
  printf 'function test_ok() { assert_same 1 1; }\n' >t_test.sh

  local output
  output=$(BASHUNIT_BOOTSTRAP=typo.sh "$BASHUNIT_PATH" --output json t_test.sh 2>/dev/null) || true
  popd >/dev/null

  assert_contains '"outcome":"invalid_arguments"' "$output"
}

# Another tool can use a name without the prefix for something else.
function test_the_setting_without_the_prefix_does_not_need_to_exist() {
  pushd "$TMP_DIR" >/dev/null
  printf 'function test_ok() { assert_same 1 1; }\n' >t_test.sh

  local ec=0
  BOOTSTRAP=other-tool "$BASHUNIT_PATH" t_test.sh >/dev/null 2>&1 || ec=$?
  BASHUNIT_BOOTSTRAP="" BOOTSTRAP=other-tool "$BASHUNIT_PATH" t_test.sh >/dev/null 2>&1 || ec=$?
  popd >/dev/null

  assert_same 0 "$ec"
}

# The nested run inherits the relative path, but not the folder.
function test_a_nested_run_in_another_folder_ignores_the_bootstrap_of_the_outer_run() {
  mkdir -p "$TMP_DIR/outer" "$TMP_DIR/other"
  printf 'BASHUNIT_BOOTSTRAP=boot.sh\n' >"$TMP_DIR/outer/.bashunitrc"
  : >"$TMP_DIR/outer/boot.sh"
  printf 'function test_inner() { assert_same 1 1; }\n' >"$TMP_DIR/other/t_test.sh"
  {
    printf 'function test_outer() {\n  cd "%s"\n' "$TMP_DIR/other"
    printf '  assert_successful_code "$("%s" t_test.sh)"\n' "$BASHUNIT_PATH"
    printf '  assert_contains "typo.sh" "$(BASHUNIT_BOOTSTRAP=typo.sh "%s" t_test.sh 2>&1)"\n}\n' "$BASHUNIT_PATH"
  } >"$TMP_DIR/outer/t_test.sh"

  local ec=0
  (cd "$TMP_DIR/outer" && "$BASHUNIT_PATH" t_test.sh) >/dev/null 2>&1 || ec=$?

  assert_same 0 "$ec"
}

# @data_provider provide_optional_bootstraps
function test_the_default_bootstrap_does_not_need_to_exist() {
  pushd "$TMP_DIR" >/dev/null
  printf 'function test_ok() { assert_same 1 1; }\n' >t_test.sh

  local ec=0
  BASHUNIT_BOOTSTRAP=$1 "$BASHUNIT_PATH" t_test.sh >/dev/null 2>&1 || ec=$?
  popd >/dev/null

  assert_same 0 "$ec"
}

function provide_optional_bootstraps() {
  bashunit::data_set ""
  bashunit::data_set "tests/bootstrap.sh"
  # The way to run without the default file.
  bashunit::data_set "/dev/null"
}

# Readable, but not a regular file. /dev/null exists everywhere the suite runs.
function test_a_bootstrap_that_is_not_a_regular_file_says_so() {
  pushd "$TMP_DIR" >/dev/null
  printf 'function test_ok() { assert_same 1 1; }\n' >t_test.sh

  local output
  output=$("$BASHUNIT_PATH" --no-parallel --env /dev/null t_test.sh 2>&1) || true
  popd >/dev/null

  assert_contains "not a regular file" "$output"
}

# The remaining case keeps the original wording, which is accurate for it. Root
# can read a mode-000 file, so ask the kernel rather than assume.
function test_an_unreadable_bootstrap_still_says_cannot_read() {
  pushd "$TMP_DIR" >/dev/null
  printf 'function test_ok() { assert_same 1 1; }\n' >t_test.sh
  : >unread.sh
  chmod 000 unread.sh
  if [ -r unread.sh ]; then
    chmod 644 unread.sh
    popd >/dev/null
    bashunit::skip "the current user can read a mode-000 file" && return
  fi

  local output
  output=$("$BASHUNIT_PATH" --no-parallel --env unread.sh t_test.sh 2>&1) || true
  chmod 644 unread.sh
  popd >/dev/null

  assert_contains "cannot read the bootstrap file" "$output"
}
