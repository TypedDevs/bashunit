#!/usr/bin/env bash
set -euo pipefail

# The report shows `Alpha` for `test_alpha`, and `--filter` takes the name of the function.
# Who copies the title finds nothing, so the run says which test was meant.

function set_up_before_script() {
  BASHUNIT_BIN="$(pwd)/bashunit"
}

function set_up() {
  WORKDIR="$(bashunit::temp_dir)"
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' 'function test_alpha() { assert_same 1 1; }'
    printf '%s\n' 'function test_beta_case() { assert_same 1 1; }'
  } >"$WORKDIR/t_test.sh"
}

function _run() { # $@ = flags
  (cd "$WORKDIR" && "$BASHUNIT_BIN" --no-parallel "$@" t_test.sh 2>&1 | strip_ansi) || true
}

function test_a_filter_matching_only_by_case_names_the_test_it_meant() {
  local output
  output="$(_run --filter Alpha)"

  assert_contains "No tests found" "$output"
  assert_contains "test_alpha" "$output"
}

# Without a similar name, the hint is the rule.
function test_a_filter_matching_nothing_states_the_rule() {
  local output
  output="$(_run --filter nothing_like_this)"

  assert_contains "No tests found" "$output"
  assert_contains "function name" "$output"
}

# The title has spaces where the name has underscores.
function test_a_humanized_title_with_a_space_names_the_test_it_meant() {
  local output
  output="$(_run --filter "Beta case")"

  assert_contains "No tests found" "$output"
  assert_contains "test_beta_case" "$output"
}

function test_an_empty_run_without_a_filter_is_unchanged() {
  local output
  output="$( (cd "$WORKDIR" && "$BASHUNIT_BIN" --no-parallel --filter '' t_test.sh 2>&1 | strip_ansi) || true)"

  assert_not_contains "function name" "$output"
}

function test_a_matching_filter_prints_no_hint() {
  local output
  output="$(_run --filter alpha)"

  assert_contains "1 passed" "$output"
  assert_not_contains "function name" "$output"
}

function test_the_hint_reaches_a_parallel_run_too() {
  local output
  output="$( (cd "$WORKDIR" && "$BASHUNIT_BIN" --parallel --filter "Beta case" t_test.sh 2>&1 | strip_ansi) || true)"

  assert_contains "No tests found" "$output"
  assert_contains "test_beta_case" "$output"
}

# Tags are free texts, so the hint lists the ones that exist.
function _run_tagged() { # $@ = flags
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' '# @tag integration'
    printf '%s\n' 'function test_alpha() { assert_same 1 1; }'
    printf '%s\n' '# @tag slow'
    printf '%s\n' 'function test_beta() { assert_same 1 1; }'
  } >"$WORKDIR/tag_test.sh"

  (cd "$WORKDIR" && "$BASHUNIT_BIN" --no-parallel "$@" tag_test.sh 2>&1 | strip_ansi) || true
}

function test_a_tag_matching_nothing_names_the_tags_that_exist() {
  local output
  output="$(_run_tagged --tag integraton)"

  assert_contains "No tests found" "$output"
  assert_contains "integration" "$output"
  assert_contains "slow" "$output"
}

function test_a_matching_tag_prints_no_hint() {
  local output
  output="$(_run_tagged --tag integration)"

  assert_contains "1 passed" "$output"
  assert_not_contains "Tags in the selected files" "$output"
}

function test_an_empty_run_without_a_tag_is_unchanged() {
  local output
  output="$(_run_tagged --filter nothing_like_this)"

  assert_not_contains "Tags in the selected files" "$output"
}

# An empty list of tags would say nothing.
function test_a_tag_against_an_untagged_file_says_there_are_none() {
  printf '%s\n' '#!/usr/bin/env bash' \
    'function test_untagged() { assert_same 1 1; }' >"$WORKDIR/untagged_test.sh"

  # `|| true`: an empty run exits 1, which under --strict (set -e, pipefail)
  # would abort the assignment before the assertions ran.
  local output
  output="$(cd "$WORKDIR" && "$BASHUNIT_BIN" --no-parallel --tag anything untagged_test.sh 2>&1 |
    strip_ansi || true)"

  assert_contains "No test in the selected files carries a '# @tag'" "$output"
  assert_not_contains "Tags in the selected files" "$output"
}
