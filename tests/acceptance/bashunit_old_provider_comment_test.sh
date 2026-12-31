#!/usr/bin/env bash
set -euo pipefail

# `# data_provider` without the "@" is the form from before 0.20. It works and warns.

function set_up() {
  DIR="$(bashunit::temp_dir)"
  # The outer run can export it.
  unset BASHUNIT_NO_DEPRECATION_WARNINGS
  printf 'function test_without_a_provider() { assert_true true; }\n' >"$DIR/a_test.sh"
  write_file_with_old_comment "$DIR/b_test.sh" b
  write_file_with_old_comment "$DIR/c_test.sh" c
}

# Arguments: $1 - the file, $2 - a letter for the names in it
function write_file_with_old_comment() {
  {
    printf 'function provide_%s() { echo one; echo two; }\n' "$2"
    # Not above a function, so it is only a text.
    printf '# data_provider is a comment\n\n\n\n'
    printf '# data_provider provide_%s\nfunction %s() { assert_not_empty "$1"; }\n' "$2" "test_first_$2"
    printf '# data_provider provide_%s\nfunction %s() { assert_not_empty "$1"; }\n' "$2" "test_second_$2"
  } >"$1"
}

# @data_provider provide_runs
function test_the_old_comment_works_and_warns_once_with_its_first_place() {
  run_bashunit "$@" "$DIR/a_test.sh" "$DIR/b_test.sh" "$DIR/c_test.sh" >"$DIR/out" 2>"$DIR/err"

  assert_same "Deprecated: \`# data_provider\` at $DIR/b_test.sh:6. Use \`# @data_provider\` instead." \
    "$(strip_ansi <"$DIR/err")"
  assert_file_not_contains "$DIR/out" "Deprecated"
}

function provide_runs() {
  local mode
  for mode in --parallel --no-parallel; do
    bashunit::data_set "$mode"
    # These do not count the tests first, so the workers find the comments.
    bashunit::data_set "$mode" --output json
    bashunit::data_set "$mode" --output tap
  done
}

function test_the_old_comment_gives_the_arguments() {
  assert_contains "9 passed, 9 total" "$(run_bashunit --no-parallel "$DIR" 2>/dev/null | strip_ansi)"
}

function test_the_new_comment_does_not_warn() {
  sed 's/# data_provider provide/# @data_provider provide/' "$DIR/b_test.sh" >"$DIR/n_test.sh"

  assert_empty "$(run_bashunit "$DIR/n_test.sh" 2>&1 >/dev/null)"
}

function test_the_warning_about_the_old_comment_can_be_switched_off() {
  export BASHUNIT_NO_DEPRECATION_WARNINGS=true

  assert_empty "$(run_bashunit --parallel --output json "$DIR/b_test.sh" 2>&1 >/dev/null)"
}
