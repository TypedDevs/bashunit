#!/usr/bin/env bash

function set_up_before_script() {
  D="tests/acceptance/fixtures"
  FILES="$D/test_shard_a.sh $D/test_shard_b.sh $D/test_shard_c.sh $D/test_shard_d.sh"
}

# Runs the four shard fixtures through a shard and prints which ran, sorted.
function shard_run() {
  local order_file
  order_file="$(mktemp)"
  # shellcheck disable=SC2086
  BASHUNIT_TEST_ORDER_FILE="$order_file" \
    run_bashunit --no-parallel "$@" $FILES >/dev/null 2>&1
  sort "$order_file" | tr '\n' ' ' | sed 's/ *$//'
  rm -f "$order_file"
}

function test_shard_1_of_2_runs_its_slice() {
  assert_same "a c" "$(shard_run --shard 1/2)"
}

function test_shard_2_of_2_runs_its_slice() {
  assert_same "b d" "$(shard_run --shard 2/2)"
}

function test_shards_are_disjoint_and_cover_the_whole_suite() {
  local union
  union="$(printf '%s %s' "$(shard_run --shard 1/2)" "$(shard_run --shard 2/2)" |
    tr ' ' '\n' | sort | tr '\n' ' ' | sed 's/ *$//')"

  assert_same "a b c d" "$union"
}

function test_shard_reads_leading_zeros_as_decimal() {
  assert_same "b d" "$(shard_run --shard 02/002)"
  assert_same "a" "$(shard_run --shard 1/012)"
  assert_same "b d" "$(BASHUNIT_SHARD_INDEX=02 BASHUNIT_SHARD_TOTAL=02 shard_run)"
}

function test_shard_accepts_eight_and_nine_with_leading_zeros() {
  assert_same "" "$(shard_run --shard 08/09)"
  # shellcheck disable=SC2086
  assert_contains "0 tests" "$(run_bashunit --list --shard 08/09 $FILES 2>&1)"
}

function test_shard_names_the_value_that_it_rejects() {
  # shellcheck disable=SC2086
  assert_contains "1 <= index <= total (e.g. 1/4), got '1/99999999999999999999'." \
    "$(run_bashunit --shard 1/99999999999999999999 $FILES 2>&1)"
}

# @data_provider provide_half_shards
function test_shard_env_rejects_one_half_alone() {
  local ec=0 output
  # shellcheck disable=SC2086
  output=$(BASHUNIT_SHARD_INDEX=$1 BASHUNIT_SHARD_TOTAL=$2 run_bashunit --list $FILES 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "BASHUNIT_SHARD_INDEX and BASHUNIT_SHARD_TOTAL need each other, got '$1' and '$2'." "$output"
}

function provide_half_shards() {
  bashunit::data_set 2 ""
  bashunit::data_set "" 4
}

function test_shard_rejects_index_greater_than_total() {
  # shellcheck disable=SC2086
  assert_general_error \
    "$(run_bashunit --no-parallel --shard 3/2 $FILES 2>&1)"
}

function test_shard_rejects_non_numeric_input() {
  # shellcheck disable=SC2086
  assert_general_error \
    "$(run_bashunit --no-parallel --shard x/2 $FILES 2>&1)"
}

## BASHUNIT_SHARD_INDEX/BASHUNIT_SHARD_TOTAL set directly (bypassing the --shard
## flag's own parser) used to reach unguarded arithmetic in main/run.sh: a zero
## or non-numeric total crashed with a raw "division by 0" shell error, and an
## out-of-range index silently printed "No tests found" -- neither produced the
## "Error:"-prefixed message every other invalid setting gives.
## validate_config_or_exit now checks both directly, same as every other
## BASHUNIT_* numeric setting.
function test_shard_env_rejects_zero_total() {
  # Inlined rather than `output="$(...)"` on its own line: under --strict
  # (set -euo pipefail) a bare assignment from a failing command substitution
  # aborts the test before the assertion below ever runs, same as the two
  # --shard-flag tests above. This one fails via a bashunit that now exits 1
  # on purpose, so it must survive strict mode exactly like they do.
  # shellcheck disable=SC2086
  assert_contains "Error:" \
    "$(BASHUNIT_SHARD_INDEX=1 BASHUNIT_SHARD_TOTAL=0 \
      run_bashunit --no-parallel $FILES 2>&1)"
}

function test_shard_env_rejects_non_numeric_total() {
  # shellcheck disable=SC2086
  assert_contains "Error:" \
    "$(BASHUNIT_SHARD_INDEX=1 BASHUNIT_SHARD_TOTAL=x \
      run_bashunit --no-parallel $FILES 2>&1)"
}

function test_shard_env_rejects_index_greater_than_total() {
  # shellcheck disable=SC2086
  assert_contains "Error:" \
    "$(BASHUNIT_SHARD_INDEX=3 BASHUNIT_SHARD_TOTAL=2 \
      run_bashunit --no-parallel $FILES 2>&1)"
}

function test_shard_env_accepts_a_valid_direct_spec() {
  assert_same "a c" \
    "$(BASHUNIT_SHARD_INDEX=1 BASHUNIT_SHARD_TOTAL=2 shard_run)"
}

function test_shard_composes_with_parallel() {
  local order_file count
  order_file="$(mktemp)"
  # shellcheck disable=SC2086
  BASHUNIT_TEST_ORDER_FILE="$order_file" \
    run_bashunit --parallel --shard 1/2 $FILES >/dev/null 2>&1
  count=$(tr -cd 'a-d' <"$order_file" | wc -c | tr -d ' ')
  rm -f "$order_file"

  assert_same "2" "$count"
}
