#!/usr/bin/env bash
set -euo pipefail

# All rows of a data provider had the same name in the reports, and GitLab for example
# only shows the first of several tests with one name.

function set_up() {
  DIR="$(bashunit::temp_dir)"
  cat >"$DIR/a_test.sh" <<'EOF'
# @data_provider provide_states
function test_state() {
  case "$1" in
  skipped) bashunit::skip ;;
  planned) bashunit::todo ;;
  error) missing_command_of_a_row ;;
  risky) ;;
  *) assert_same "good" "$1" ;;
  esac
}
function provide_states() {
  bashunit::data_set good
  bashunit::data_set "not so
good"
  bashunit::data_set skipped
  bashunit::data_set planned
  bashunit::data_set error
  bashunit::data_set risky
}
function tear_down_after_script() { false; }
EOF
}

# @data_provider provide_row_modes
function test_the_reports_name_the_row() {
  run_bashunit "$1" --report-json "$DIR/report.json" --report-junit "$DIR/report.xml" \
    --report-tap "$DIR/report.tap" "$DIR" >/dev/null 2>&1 || true

  local expected
  expected=$'State (\'error\')\nState (\'good\')\nState (\'not so…\')\nState (\'planned\')\n'
  expected=$expected$'State (\'risky\')\nState (\'skipped\')\nTear down after script'
  assert_same "$expected" "$(sed -n 's/.*"name": "\([^"]*\)".*/\1/p' "$DIR/report.json" | sort)"
  assert_file_contains "$DIR/report.xml" 'name="State (&apos;good&apos;)"'
  assert_file_contains "$DIR/report.xml" 'name="State (&apos;not so…&apos;)"'
  assert_file_contains "$DIR/report.tap" " - State ('skipped') # SKIP"
  assert_file_contains "$DIR/report.tap" " - Tear down after script"$'\n'
}

function provide_row_modes() {
  bashunit::data_set --no-parallel
  bashunit::data_set --parallel
}
