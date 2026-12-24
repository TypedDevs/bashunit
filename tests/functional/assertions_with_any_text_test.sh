#!/usr/bin/env bash
set -euo pipefail

# The verdict must not depend on the length of a text, on a backslash in it, or on a byte that
# is no character. On macOS, sed stops at such a byte, and two different texts were both empty.

# @data_provider provide_texts
function test_assert_equals_has_the_same_rules_for_every_text() {
  local text=$1

  assert_assertion_passes assert_equals "$text" $'\033[31m'"$text"$'\033[0m'
  assert_assertion_passes assert_equals "$text end" "$text"$'\n\t end\n'
  assert_assertion_passes assert_not_equals "$text A" "$text B"
  assert_assertion_fails assert_equals "$text A" "$text B"
  assert_assertion_fails assert_not_equals "$text end" "$text"$'\n\t end\n'
}

function provide_texts() {
  local long
  long="$(printf 'line %s\n' $(seq 1000 1200))"
  bashunit::data_set "short"
  bashunit::data_set 'a \ backslash'
  bashunit::data_set $'caf\351'
  bashunit::data_set $'caf\351 with a \\ backslash'
  bashunit::data_set "$long"
  bashunit::data_set "$long"$' caf\351'
}

function test_a_format_can_have_a_byte_that_is_no_character() {
  assert_assertion_passes assert_string_matches_format $'caf\351 %d' $'caf\351 12'
  assert_assertion_passes assert_string_matches_format $'caf\351\n%s' $'caf\351\n\350'
  assert_assertion_fails assert_string_matches_format $'caf\351 %d' $'caf\350 12'
  assert_assertion_fails assert_string_not_matches_format $'caf\351' $'caf\351'
}

function test_a_snapshot_without_colors_can_have_a_byte_that_is_no_character() {
  local file
  file="$(bashunit::temp_dir)/a.snapshot"
  printf 'caf\351\n' >"$file"

  assert_assertion_passes assert_match_snapshot_ignore_colors $'\033[31mcaf\351\033[0m' "$file"
  assert_assertion_fails assert_match_snapshot_ignore_colors $'\033[31mth\351\033[0m' "$file"
}

function test_a_snapshot_with_a_placeholder_can_have_a_byte_that_is_no_character() {
  local file
  file="$(bashunit::temp_dir)/a.snapshot"
  printf 'caf\351 ::ignore:: end\n' >"$file"

  assert_assertion_passes assert_match_snapshot $'caf\351 today end' "$file"
  assert_assertion_fails assert_match_snapshot $'caf\350 today end' "$file"
}

function test_a_failure_of_assert_equals_shows_the_lines() {
  export BASHUNIT_SIMPLE_OUTPUT=false
  local output
  output=$(assert_equals $'\none\n\ttwo' $'one\n\033[31mthree\033[0m\n')

  assert_contains "one…" "$output"
  assert_not_contains "onet" "$output"
}
