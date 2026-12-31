#!/usr/bin/env bash
set -euo pipefail

# A snapshot without a name has the name of the test function, so all rows of a data provider
# share one file, and each row but the first fails. docs/assertions.md says so.

function set_up_before_script() {
  BASHUNIT_BIN="$(pwd)/bashunit"
}

function set_up() {
  WORKDIR="$(mktemp -d)"
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' 'function provide_values() { echo "alpha"; echo "beta"; }'
    printf '%s\n' '# @data_provider provide_values'
    printf '%s\n' 'function test_shared_snapshot() { assert_match_snapshot "value is $1"; }'
  } >"$WORKDIR/p_test.sh"
}

function tear_down() {
  rm -rf "$WORKDIR"
}

function _run() {
  (cd "$WORKDIR" && "$BASHUNIT_BIN" --no-parallel p_test.sh 2>&1) || true
}

function test_a_second_data_set_fails_against_the_first_ones_snapshot() {
  _run >/dev/null # first run creates the snapshot for the first data set

  local output
  output="$(_run)"

  assert_contains "Expected to match the snapshot" "$output"
  assert_contains "1 passed" "$output"
}

# A file for each row would leave the existing snapshots without an owner.
function test_one_snapshot_file_is_still_written_for_all_data_sets() {
  _run >/dev/null

  local count
  count=$(find "$WORKDIR/snapshots" -name '*.snapshot' | wc -l | tr -d ' ')

  assert_same 1 "$count"
}

function test_a_plain_test_mismatch_says_nothing_about_providers() {
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' 'function test_plain() { assert_match_snapshot "$SNAP_VALUE"; }'
  } >"$WORKDIR/q_test.sh"

  (cd "$WORKDIR" && SNAP_VALUE=one "$BASHUNIT_BIN" --no-parallel q_test.sh >/dev/null 2>&1) || true

  local output
  output="$( (cd "$WORKDIR" && SNAP_VALUE=two "$BASHUNIT_BIN" --no-parallel q_test.sh 2>&1) || true)"

  assert_contains "snapshot" "$output"
  assert_not_contains "data provider" "$output"
}
