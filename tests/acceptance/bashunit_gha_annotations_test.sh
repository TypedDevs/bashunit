#!/usr/bin/env bash

# GitHub reads the annotations from the job log, so they have to go to stdout.
#
# Only the outermost run writes them. This suite is a run itself, so a test clears
# _BASHUNIT_GHA_ANNOTATIONS_CLAIMED to be the outermost one. Such a run also writes to
# $GITHUB_STEP_SUMMARY, so that is empty, or the fixtures would show up on the job page.

function set_up_before_script() {
  FIXTURE="./tests/acceptance/fixtures/test_bashunit_when_log_junit.sh"
}

function test_annotations_reach_stdout_inside_github_actions() {
  local output
  output="$(_BASHUNIT_GHA_ANNOTATIONS_CLAIMED='' GITHUB_STEP_SUMMARY='' GITHUB_ACTIONS=true \
    run_bashunit --no-parallel --no-color \
    "$FIXTURE")" || true

  assert_contains "::error file=$FIXTURE" "$output"
  assert_contains "title=Failure" "$output"
}

function test_the_annotation_carries_the_failing_line() {
  local output
  output="$(_BASHUNIT_GHA_ANNOTATIONS_CLAIMED='' GITHUB_STEP_SUMMARY='' GITHUB_ACTIONS=true \
    run_bashunit --no-parallel --no-color \
    "$FIXTURE")" || true

  assert_matches "::error file=[^,]*,line=[0-9]+,title=" "$output"
}

function test_nothing_extra_is_printed_outside_github_actions() {
  local output
  output="$(GITHUB_ACTIONS='' run_bashunit --no-parallel --no-color \
    "$FIXTURE")" || true

  assert_not_contains "::error" "$output"
}

# This run is a nested one, and CI has GITHUB_ACTIONS=true.
function test_a_nested_run_never_annotates_the_parents_log() {
  local output
  output="$(GITHUB_ACTIONS=true run_bashunit --no-parallel --no-color \
    "$FIXTURE")" || true

  assert_not_contains "::error" "$output"
}

function test_never_suppresses_annotations_inside_github_actions() {
  local output
  output="$(_BASHUNIT_GHA_ANNOTATIONS_CLAIMED='' GITHUB_STEP_SUMMARY='' GITHUB_ACTIONS=true \
    run_bashunit --no-parallel --no-color \
    --gha-annotations never "$FIXTURE")" || true

  assert_not_contains "::error" "$output"
}

function test_always_emits_annotations_outside_github_actions() {
  local output
  output="$(run_bashunit --no-parallel --no-color \
    --gha-annotations always "$FIXTURE")" || true

  assert_contains "::error file=$FIXTURE" "$output"
}

function test_a_multi_line_message_stays_one_annotation() {
  local output
  output="$(_BASHUNIT_GHA_ANNOTATIONS_CLAIMED='' GITHUB_STEP_SUMMARY='' GITHUB_ACTIONS=true \
    run_bashunit --no-parallel --no-color \
    "$FIXTURE")" || true

  # One failing test, so one ::error line, with the newlines percent-encoded.
  assert_same "1" "$(printf '%s\n' "$output" | grep -c '^::error' | tr -d ' ')"
  assert_contains "%0A" "$output"
}

function test_log_gha_still_writes_the_file_without_duplicating_stdout() {
  local log_file
  log_file="$(bashunit::temp_file)"

  local output
  output="$(_BASHUNIT_GHA_ANNOTATIONS_CLAIMED='' GITHUB_STEP_SUMMARY='' GITHUB_ACTIONS=true \
    run_bashunit --no-parallel --no-color \
    --log-gha "$log_file" "$FIXTURE")" || true

  assert_contains "::error" "$(cat "$log_file")"
  assert_same "1" "$(printf '%s\n' "$output" | grep -c '^::error' | tr -d ' ')"
}

function test_annotations_survive_parallel_aggregation() {
  local output
  output="$(_BASHUNIT_GHA_ANNOTATIONS_CLAIMED='' GITHUB_STEP_SUMMARY='' GITHUB_ACTIONS=true \
    run_bashunit --parallel --no-color \
    "$FIXTURE")" || true

  assert_contains "::error file=$FIXTURE" "$output"
}

function test_log_gha_appears_in_the_help() {
  assert_contains "--log-gha" "$(./bashunit test --help)"
}

function test_an_unknown_mode_is_a_usage_error() {
  local ec=0
  local output
  output="$(run_bashunit --no-parallel \
    --gha-annotations sometimes "$FIXTURE" 2>&1)" || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "sometimes" "$output"
  assert_contains "auto, always, never" "$output"
}

# A "," ends a property and a ":" is not allowed in it either, unlike in the message.
function test_a_comma_in_a_custom_title_does_not_split_the_properties() {
  local dir
  dir="$(bashunit::temp_dir gha_title_comma)"
  {
    printf 'function test_titled() {\n'
    printf '  bashunit::set_test_title "Rejects a,b when x:y is set"\n'
    printf '  assert_same "expected" "actual"\n'
    printf '}\n'
  } >"$dir/title_test.sh"

  local output
  output="$(_BASHUNIT_GHA_ANNOTATIONS_CLAIMED='' GITHUB_STEP_SUMMARY='' GITHUB_ACTIONS=true \
    run_bashunit --no-parallel --no-color \
    "$dir/title_test.sh")" || true

  local annotation
  annotation="$(printf '%s\n' "$output" | grep '^::error' | head -1)"
  # Everything before the `::` that starts the message is the property list.
  local props="${annotation%%::*}"
  props="${annotation#::error }"
  props="${props%%::*}"

  assert_not_contains "a,b" "$props"
  assert_contains "%2C" "$props"
  assert_contains "%3A" "$props"
}
