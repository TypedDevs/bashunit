#!/usr/bin/env bash

# `make test` has to find the tests in every folder, as `./bashunit tests/` does.

ROOT_DIR=""

function set_up_before_script() {
  ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
}

# Only lines that start with `tests/`, because make can print the folder that it enters. Without
# MAKEFLAGS, because this test can run under `make test`.
function collection_from_make() {
  (cd "$ROOT_DIR" && MAKEFLAGS='' make --no-print-directory test/list 2>/dev/null) |
    grep '^tests/' | LC_ALL=C sort
}

function collection_from_disk() {
  (cd "$ROOT_DIR" && find tests -name '*[tT]est.sh' -not -path '*/fixtures/*' | LC_ALL=C sort)
}

# Not in a helper, because bashunit::skip_if takes the name of the test from a fixed place on the
# stack. Without make, there is nothing to compare.
NO_MAKE="! command -v make >/dev/null 2>&1"

function test_make_test_collects_every_test_file_on_disk() {
  bashunit::skip_if "$NO_MAKE" "make is not installed"

  assert_same "$(collection_from_disk)" "$(collection_from_make)"
}

# Fixtures are no tests, although some of their names end like one.
function test_make_test_collects_no_fixture() {
  bashunit::skip_if "$NO_MAKE" "make is not installed"

  assert_not_contains "fixtures/" "$(collection_from_make)"
}

# The guard above is only meaningful if fixtures that would be caught still exist.
function test_fixtures_that_would_be_swept_in_still_exist() {
  local trap_files
  trap_files=$(cd "$ROOT_DIR" && find tests -path '*/fixtures/*' -name '*[tT]est.sh' | wc -l | tr -d ' ')

  assert_greater_than "0" "$trap_files"
}
