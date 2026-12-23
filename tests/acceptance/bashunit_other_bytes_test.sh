#!/usr/bin/env bash
set -euo pipefail

# From Bash 5.0 to 5.2 with a UTF-8 locale, `read` takes what is behind an unfinished letter
# for a part of it. An accent in Latin-1 at the end of a line must not hide the next line.

function set_up() {
  DIR="$(bashunit::temp_dir)"
}

# Writes stdin to the test file, with the real byte for each \351.
function _write_test_file() {
  env LC_ALL=C awk '{ gsub(/\\351/, "\351"); print }' >"$DIR/a_test.sh"
}

function _summary() {
  run_bashunit --no-color "$@" "$DIR/a_test.sh" 2>&1 | env LC_ALL=C grep "^Tests:" || true
}

function test_a_reason_to_skip_does_not_hide_the_next_annotation() {
  _write_test_file <<'EOF'
# @skip caf\351
function test_first_reason() { assert_same 1 2; }
# @skip not ready
function test_second_reason() { assert_same 1 2; }
# @skip caf\351
function test_third_reason() { assert_same 1 2; }
# @data_provider provide_one_value
function test_behind_the_reasons() { assert_same one "$1"; }
function provide_one_value() { bashunit::data_set one; }
EOF

  assert_same "Tests:      1 passed, 3 skipped, 4 total" "$(_summary --no-parallel)"
  assert_same "Tests:      1 passed, 3 skipped, 4 total" "$(_summary --parallel)"
}

function test_a_tag_does_not_hide_the_next_one() {
  _write_test_file <<'EOF'
# @tag caf\351
function test_first_tag() { assert_same 1 2; }
# @tag fast
function test_second_tag() { assert_same 1 1; }
EOF

  assert_same "Tests:      1 passed, 1 total" "$(_summary --tag fast)"
  assert_same "Tests:      1 failed, 1 total" "$(_summary --tag $'caf\351')"
}

function test_the_output_of_a_test_does_not_hide_its_result() {
  printf '%s\n' "function test_with_a_nul() { printf 'x\\351\\0'; assert_same 1 1; }" >"$DIR/a_test.sh"

  assert_same "Tests:      1 passed, 1 total" "$(_summary --no-parallel)"
  assert_same "Tests:      1 passed, 1 total" "$(_summary --parallel)"
}

function test_a_skipped_test_is_shown_with_its_reason() {
  _write_test_file <<'EOF'
# @skip caf\351
function test_shown_reason() { assert_same 1 2; }
EOF

  assert_contains $'Skipped: Shown reason    caf\351' "$(run_bashunit --no-color --no-parallel "$DIR/a_test.sh")"
  assert_contains "ok 1 - Shown reason # SKIP caf" \
    "$(run_bashunit --no-color --no-parallel --output tap "$DIR/a_test.sh")"
}

function provide_run_modes() {
  bashunit::data_set --no-parallel
  bashunit::data_set --parallel
}

# On macOS, sed and tr stop at such a byte. All that came behind it was missing in the lists
# at the end of a run.
# @data_provider provide_run_modes
function test_the_details_of_all_tests_are_shown() {
  _write_test_file <<'EOF'
function test_a() { echo 'caf\351 a'; assert_same 'caf\351 x' b; }
function test_b() { assert_same the_last value; }
function test_c() { bashunit::skip 'caf\351 a'; }
function test_d() { bashunit::skip "a later reason"; }
EOF
  local output
  output=$(run_bashunit --no-color "$1" --show-skipped "$DIR/a_test.sh" 2>&1) || true

  assert_contains "the_last" "${output#*There were 2 failures}"
  assert_contains "a later reason" "${output#*There were 2 skipped tests}"
  assert_not_contains "llegal byte" "$output"
}

function test_the_line_to_run_a_test_again_keeps_the_letters_of_its_name() {
  echo 'function test_größe_and_schön() { assert_same 1 2; }' >"$DIR/a_test.sh"
  local output
  output=$(run_bashunit --no-color --no-parallel "$DIR/a_test.sh" 2>&1) || true

  assert_contains "a_test.sh::test_größe_and_schön" "$output"
  assert_not_contains "llegal byte" "$output"
}
