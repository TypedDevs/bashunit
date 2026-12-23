#!/usr/bin/env bash
set -euo pipefail

# The reports say why a test was skipped or what is left to do, like the console.

function set_up() {
  DIR="$(bashunit::temp_dir)"
  printf '%s\n' 'function test_skipped() { bashunit::skip "needs <jq> & \"git\""; }' \
    'function test_skipped_without_reason() { bashunit::skip; }' \
    'function test_planned() { bashunit::todo "write it in May"; }' \
    'function test_planned_some_day() { bashunit::todo; }' \
    '# @skip on this system' 'function test_annotated() { assert_same 1 2; }' \
    'function test_two_reasons() { bashunit::skip "the first"; bashunit::skip "the second"; }' \
    'function test_two_kinds() { bashunit::skip "not here"; bashunit::todo "the plan"; }' \
    'function test_skipped_in_a_subshell() { (bashunit::skip "in a subshell"); }' \
    'function test_planned_in_a_loop() { echo | while read -r _; do bashunit::todo "in a loop"; done; }' \
    'function test_planned_later() { bashunit::skip "not now"; (bashunit::todo); }' \
    'function test_long_reason() { bashunit::skip "$(printf "%05000d" 7)"; }' >"$DIR/a_test.sh"
}

# @data_provider provide_modes
function test_the_junit_report_has_the_reasons() {
  run_bashunit "$1" --report-junit "$DIR/report.xml" "$DIR" >/dev/null || true

  assert_file_contains "$DIR/report.xml" '<skipped message="needs &lt;jq&gt; &amp; &quot;git&quot;"/>'
  assert_file_contains "$DIR/report.xml" '<skipped/>'
  assert_file_contains "$DIR/report.xml" '<skipped message="Test incomplete: write it in May"/>'
  assert_file_contains "$DIR/report.xml" '<skipped message="Test incomplete"/>'
  assert_file_contains "$DIR/report.xml" '<skipped message="on this system"/>'
  assert_file_contains "$DIR/report.xml" '<skipped message="the first"/>'
  assert_file_contains "$DIR/report.xml" "$(printf "%050d" 7)\"/>"
}

# @data_provider provide_modes
function test_the_tap_report_has_the_reasons() {
  run_bashunit "$1" --report-tap "$DIR/report.tap" "$DIR" >/dev/null || true

  assert_file_contains "$DIR/report.tap" "Skipped # SKIP needs <jq> & \"git\""$'\n'
  assert_file_contains "$DIR/report.tap" "Skipped without reason # SKIP"$'\n'
  assert_file_contains "$DIR/report.tap" "Planned # TODO write it in May"$'\n'
  assert_file_contains "$DIR/report.tap" "Planned some day # TODO"$'\n'
  assert_file_contains "$DIR/report.tap" "Annotated # SKIP on this system"$'\n'
  assert_file_contains "$DIR/report.tap" "Two reasons # SKIP the first"$'\n'
  assert_file_contains "$DIR/report.tap" "Two kinds # TODO the plan"$'\n'
  assert_file_contains "$DIR/report.tap" "Skipped in a subshell # SKIP in a subshell"$'\n'
  assert_file_contains "$DIR/report.tap" "Planned in a loop # TODO in a loop"$'\n'
  assert_file_contains "$DIR/report.tap" "Planned later # TODO"$'\n'
}

# @data_provider provide_modes
function test_the_json_report_has_the_reasons() {
  run_bashunit "$1" --report-json "$DIR/report.json" "$DIR" >/dev/null || true

  assert_file_contains "$DIR/report.json" '"message": "needs <jq> & \"git\""'
  assert_file_contains "$DIR/report.json" '"message": "write it in May"'
  assert_file_contains "$DIR/report.json" '"message": "on this system"'
}

# The output of a test had the text of the failure once more, or the progress characters.
# @data_provider provide_modes
function test_the_reports_keep_the_output_apart_from_the_result() {
  local detail
  printf '%s\n' 'function test_talks() { echo "one"; echo "two"; assert_same 1 2; }' >"$DIR/a_test.sh"

  for detail in --detailed --simple; do
    run_bashunit "$1" "$detail" --report-junit "$DIR/report.xml" --report-tap "$DIR/report.tap" "$DIR" \
      >/dev/null 2>&1 || true

    assert_file_contains "$DIR/report.xml" $'<system-out>one\ntwo</system-out>'
    assert_file_contains "$DIR/report.tap" $'  output: |\n    one\n    two\n  ...'
  done
}

function provide_modes() {
  bashunit::data_set --no-parallel
  bashunit::data_set --parallel
}
