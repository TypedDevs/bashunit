#!/usr/bin/env bash

# shellcheck disable=SC2034,SC2329 # Mock functions are invoked indirectly

function set_up_before_script() {
  _TEMP_OUTPUT_FILE=""
}

function set_up() {
  # Reset all report arrays before each test
  _BASHUNIT_REPORTS_TEST_FILES=()
  _BASHUNIT_REPORTS_TEST_NAMES=()
  _BASHUNIT_REPORTS_TEST_STATUSES=()
  _BASHUNIT_REPORTS_TEST_DURATIONS=()
  _BASHUNIT_REPORTS_TEST_ASSERTIONS=()
  _BASHUNIT_REPORTS_TEST_FAILURES=()
  _BASHUNIT_REPORTS_TEST_LINES=()
  _BASHUNIT_REPORTS_TEST_RETRIES=()
  _BASHUNIT_REPORTS_TEST_OUTPUTS=()
  _BASHUNIT_REPORTS_CURRENT_OUTPUT=""
  _BASHUNIT_TEST_LOCATION=""

  # Unset report env vars by default
  unset BASHUNIT_LOG_JUNIT
  unset BASHUNIT_REPORT_HTML
  unset BASHUNIT_LOG_GHA
  unset BASHUNIT_REPORT_TAP

  # These tests ask whether a *file* report was configured. Stdout annotations
  # and the Markdown step summary are two further reasons to collect rows, and
  # both switch themselves on inside GitHub Actions, so pin them off to keep the
  # answer independent of the ambient CI environment.
  export BASHUNIT_GHA_ANNOTATIONS=never
  unset GITHUB_STEP_SUMMARY
  unset BASHUNIT_REPORT_MD

  # Create temp file for output tests
  _TEMP_OUTPUT_FILE=$(mktemp)
}

function tear_down() {
  # Clean up temp files
  [[ -n "$_TEMP_OUTPUT_FILE" && -f "$_TEMP_OUTPUT_FILE" ]] && rm -f "$_TEMP_OUTPUT_FILE"

  # Restore env vars
  unset BASHUNIT_LOG_JUNIT
  unset BASHUNIT_REPORT_HTML
  unset BASHUNIT_LOG_GHA
  unset BASHUNIT_GHA_ANNOTATIONS
  unset BASHUNIT_REPORT_MD
}

function _reports_is_enabled_state() {
  local state="disabled"
  if bashunit::reports::is_enabled; then
    state="enabled"
  fi
  echo "$state"
}

function test_reports_is_enabled_false_when_no_report_configured() {
  unset BASHUNIT_LOG_JUNIT BASHUNIT_REPORT_HTML BASHUNIT_LOG_GHA BASHUNIT_REPORT_TAP BASHUNIT_REPORT_JSON
  assert_same "disabled" "$(_reports_is_enabled_state)"
}

function test_reports_is_enabled_true_when_a_report_is_configured() {
  unset BASHUNIT_LOG_JUNIT BASHUNIT_REPORT_HTML BASHUNIT_LOG_GHA BASHUNIT_REPORT_TAP BASHUNIT_REPORT_JSON
  export BASHUNIT_REPORT_JSON="$_TEMP_OUTPUT_FILE"
  local state
  state="$(_reports_is_enabled_state)"
  unset BASHUNIT_REPORT_JSON
  assert_same "enabled" "$state"
}

# === No-report-output short circuit ===

function test_add_test_skips_tracking_without_report_output() {
  local before after

  before=${#_BASHUNIT_REPORTS_TEST_NAMES[@]}

  bashunit::reports::add_test "file.sh" "a test" 0 0 passed

  after=${#_BASHUNIT_REPORTS_TEST_NAMES[@]}

  assert_same "$before" "$after"
}

function test_parallel_spool_roundtrips_concurrent_arbitrary_fields() {
  local dir
  dir="$(bashunit::temp_dir)"
  local REPORTS_OUTPUT_PATH="$dir/records"
  local BASHUNIT_REPORT_JSON="$dir/out.json"
  local _BASHUNIT_PARALLEL_ENABLED=true
  local _BASHUNIT_REPORTS_FILE_ORDINAL=1
  local _BASHUNIT_REPORTS_CONTROL_RECORD_ORDINAL=0
  local _BASHUNIT_REPORTS_RECORD_SCOPE=control
  local file="a/'b\c"$'\t\n\037'"ü.sh"
  local name="test 'quoted'\\"$'\t\n\037'"名"
  local message="failure 'quoted'\\"$'\t\n\037'"é"$'\n\n'
  local output="output 'quoted'\\"$'\t\n\037'"雪"$'\n\n'
  local i j n matches
  for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
    (
      _BASHUNIT_REPORTS_RECORD_SCOPE=worker
      _BASHUNIT_REPORTS_WORKER_RECORD_ORDINAL=0
      _BASHUNIT_RUNNER_RESULT_ORDINAL=$i
      _BASHUNIT_TEST_LOCATION="$file $i:27"
      for j in 1 2 3 4; do
        bashunit::reports::set_current_test_output "$output$i/$j"$'\n\n'
        bashunit::reports::add_test_failed "$file $i" "$name $i/$j" "$i" "$j" "$message$i/$j"$'\n\n'
      done
    ) &
  done
  wait
  _BASHUNIT_RUNNER_RESULT_ORDINAL=13
  bashunit::reports::add_test_passed "" "" 0 0

  bashunit::reports::load_spooled

  assert_same 49 "${#_BASHUNIT_REPORTS_TEST_NAMES[@]}"
  for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
    for j in 1 2 3 4; do
      matches=0
      for n in "${!_BASHUNIT_REPORTS_TEST_NAMES[@]}"; do
        [ "${_BASHUNIT_REPORTS_TEST_NAMES[n]}" = "$name $i/$j" ] || continue
        matches=$((matches + 1))
        assert_same "$file $i" "${_BASHUNIT_REPORTS_TEST_FILES[n]}"
        assert_same failed "${_BASHUNIT_REPORTS_TEST_STATUSES[n]}"
        assert_same "$i" "${_BASHUNIT_REPORTS_TEST_DURATIONS[n]}"
        assert_same "$j" "${_BASHUNIT_REPORTS_TEST_ASSERTIONS[n]}"
        assert_same 27 "${_BASHUNIT_REPORTS_TEST_LINES[n]}"
        assert_same 0 "${_BASHUNIT_REPORTS_TEST_RETRIES[n]}"
        assert_same "$message$i/$j"$'\n\n' "${_BASHUNIT_REPORTS_TEST_FAILURES[n]}"
        assert_same "$output$i/$j"$'\n\n' "${_BASHUNIT_REPORTS_TEST_OUTPUTS[n]}"
      done
      assert_same 1 "$matches"
    done
  done
  assert_same "" "${_BASHUNIT_REPORTS_TEST_FILES[48]}"
  assert_same "" "${_BASHUNIT_REPORTS_TEST_NAMES[48]}"
  assert_same "" "${_BASHUNIT_REPORTS_TEST_FAILURES[48]}"
  assert_same "" "${_BASHUNIT_REPORTS_TEST_OUTPUTS[48]}"

  bashunit::reports::load_spooled
  assert_same 49 "${#_BASHUNIT_REPORTS_TEST_NAMES[@]}"
}

function test_parallel_spool_keeps_control_rows_and_large_output() {
  local dir
  dir="$(bashunit::temp_dir)"
  local REPORTS_OUTPUT_PATH="$dir/records"
  local BASHUNIT_REPORT_JSON="$dir/out.json"
  local _BASHUNIT_PARALLEL_ENABLED=true
  local _BASHUNIT_REPORTS_FILE_ORDINAL=1
  local _BASHUNIT_REPORTS_CONTROL_RECORD_ORDINAL=0
  local _BASHUNIT_REPORTS_RECORD_SCOPE=control
  local _BASHUNIT_RUNNER_RESULT_ORDINAL=0
  local large=""
  local block="0123456789abcdef"
  local i
  for ((i = 0; i < 15; i++)); do
    block="$block$block"
  done
  large="$block"$'\n\n'

  bashunit::reports::add_test_failed "a/same.sh" "set_up_before_script" 0 0 "hook failure"
  _BASHUNIT_RUNNER_RESULT_ORDINAL=1
  bashunit::reports::add_test_failed "a/same.sh" "provider row" 0 0 "provider failure"
  _BASHUNIT_REPORTS_FILE_ORDINAL=2
  _BASHUNIT_RUNNER_RESULT_ORDINAL=0
  _BASHUNIT_REPORTS_CONTROL_RECORD_ORDINAL=0
  bashunit::reports::set_current_test_output "$large"
  bashunit::reports::add_test_passed "b/same.sh" "large output" 0 0

  bashunit::reports::load_spooled

  assert_same 3 "${#_BASHUNIT_REPORTS_TEST_NAMES[@]}"
  assert_same "set_up_before_script" "${_BASHUNIT_REPORTS_TEST_NAMES[0]}"
  assert_same "provider row" "${_BASHUNIT_REPORTS_TEST_NAMES[1]}"
  assert_same "b/same.sh" "${_BASHUNIT_REPORTS_TEST_FILES[2]}"
  assert_same "$large" "${_BASHUNIT_REPORTS_TEST_OUTPUTS[2]}"
}

function test_parallel_spool_replays_the_order_of_the_tests_with_a_delayed_worker() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "named pipes are unavailable under Git Bash" && return
  fi

  local dir
  dir="$(bashunit::temp_dir)"
  local REPORTS_OUTPUT_PATH="$dir/records"
  local BASHUNIT_REPORT_JSON="$dir/out.json"
  local _BASHUNIT_PARALLEL_ENABLED=true
  local _BASHUNIT_REPORTS_FILE_ORDINAL=1
  local _BASHUNIT_REPORTS_CONTROL_RECORD_ORDINAL=0
  local _BASHUNIT_REPORTS_RECORD_SCOPE=control
  mkfifo "$dir/release"
  (
    _BASHUNIT_REPORTS_RECORD_SCOPE=worker
    _BASHUNIT_RUNNER_RESULT_ORDINAL=1
    IFS= read -r release <"$dir/release"
    bashunit::reports::add_test_passed "a/same.sh" "delayed" 0 1
  ) &
  local delayed_pid=$!
  (
    _BASHUNIT_REPORTS_RECORD_SCOPE=worker
    _BASHUNIT_RUNNER_RESULT_ORDINAL=2
    bashunit::reports::add_test_passed "a/same.sh" "first published" 0 1
  ) &
  wait "$!"
  _BASHUNIT_REPORTS_FILE_ORDINAL=2
  _BASHUNIT_RUNNER_RESULT_ORDINAL=0
  bashunit::reports::add_test_failed "b/same.sh" "parent failure" 0 0 "hook failure"
  printf 'release\n' >"$dir/release"
  wait "$delayed_pid"

  bashunit::reports::load_spooled

  assert_same 3 "${#_BASHUNIT_REPORTS_TEST_NAMES[@]}"
  assert_same delayed "${_BASHUNIT_REPORTS_TEST_NAMES[0]}"
  assert_same "first published" "${_BASHUNIT_REPORTS_TEST_NAMES[1]}"
  assert_same "parent failure" "${_BASHUNIT_REPORTS_TEST_NAMES[2]}"
}

function test_parallel_spool_preserves_open_file_descriptors() {
  local dir
  dir="$(bashunit::temp_dir)"
  local REPORTS_OUTPUT_PATH="$dir/records"
  local BASHUNIT_REPORT_JSON="$dir/out.json"
  local _BASHUNIT_PARALLEL_ENABLED=true
  local _BASHUNIT_REPORTS_RECORD_SCOPE=control
  local remaining=""
  printf 'caller input\n' >"$dir/input"
  bashunit::reports::add_test_passed "file.sh" "test" 0 1

  {
    bashunit::reports::load_spooled
    IFS= read -r remaining 2>/dev/null <&9 || true
  } 9<"$dir/input"

  assert_same "caller input" "$remaining"
}

function test_parallel_spool_skips_incomplete_records_and_sidecars() {
  local dir
  dir="$(bashunit::temp_dir)"
  local REPORTS_OUTPUT_PATH="$dir/records"
  local BASHUNIT_REPORT_JSON="$dir/out.json"
  local _BASHUNIT_PARALLEL_ENABLED=true
  local _BASHUNIT_REPORTS_RECORD_SCOPE=control
  local _BASHUNIT_RUNNER_RESULT_ORDINAL=4
  local truncated_token=0000000100000001000000001
  local missing_token=0000000100000002000000001
  local incomplete_token=0000000100000003000000001
  local truncated="$REPORTS_OUTPUT_PATH.$truncated_token.record"
  local missing="$REPORTS_OUTPUT_PATH.$missing_token.record"
  local incomplete="$REPORTS_OUTPUT_PATH.$incomplete_token.record"
  printf '%s\0' "file.sh" "truncated" >"$truncated"
  printf '%s\0' "file.sh" "missing" failed 0 0 "" 0 1 0 "" "" "" >"$missing"
  printf '%s\0' "file.sh" "incomplete" passed 0 1 "" 0 0 1 "" "" "" >"$incomplete"
  printf '%s' "unfinished output" >"$incomplete.output"
  printf '%s' "orphaned field_" >"$REPORTS_OUTPUT_PATH.orphan.record.failure"
  printf '%s\n' "$truncated_token" "$missing_token" "$incomplete_token" >"$REPORTS_OUTPUT_PATH"
  bashunit::reports::add_test_passed "file.sh" "complete" 0 1

  bashunit::reports::load_spooled 2>"$dir/warnings"

  assert_same 1 "${#_BASHUNIT_REPORTS_TEST_NAMES[@]}"
  assert_same complete "${_BASHUNIT_REPORTS_TEST_NAMES[0]}"
  assert_file_contains "$dir/warnings" "incomplete report record $truncated"
  assert_file_contains "$dir/warnings" "missing report field $missing.failure"
  assert_file_contains "$dir/warnings" "incomplete report field $incomplete.output"
}

# === Wrapper function tests ===

function test_add_test_snapshot_sets_snapshot_status() {
  BASHUNIT_LOG_JUNIT="report.xml"

  bashunit::reports::add_test_snapshot "test.sh" "my_test" "100" "2"

  assert_same "snapshot" "${_BASHUNIT_REPORTS_TEST_STATUSES[0]}"
}

function test_add_test_incomplete_sets_incomplete_status() {
  BASHUNIT_LOG_JUNIT="report.xml"

  bashunit::reports::add_test_incomplete "test.sh" "my_test" "100" "2"

  assert_same "incomplete" "${_BASHUNIT_REPORTS_TEST_STATUSES[0]}"
}

function test_add_test_skipped_sets_skipped_status() {
  BASHUNIT_LOG_JUNIT="report.xml"

  bashunit::reports::add_test_skipped "test.sh" "my_test" "100" "2"

  assert_same "skipped" "${_BASHUNIT_REPORTS_TEST_STATUSES[0]}"
}

function test_add_test_passed_sets_passed_status() {
  BASHUNIT_LOG_JUNIT="report.xml"

  bashunit::reports::add_test_passed "test.sh" "my_test" "100" "2"

  assert_same "passed" "${_BASHUNIT_REPORTS_TEST_STATUSES[0]}"
}

function test_add_test_failed_sets_failed_status() {
  BASHUNIT_LOG_JUNIT="report.xml"

  bashunit::reports::add_test_failed "test.sh" "my_test" "100" "2" "some error"

  assert_same "failed" "${_BASHUNIT_REPORTS_TEST_STATUSES[0]}"
  assert_same "some error" "${_BASHUNIT_REPORTS_TEST_FAILURES[0]}"
}

# === Core add_test tests ===

function test_add_test_tracks_when_junit_enabled() {
  BASHUNIT_LOG_JUNIT="report.xml"

  bashunit::reports::add_test "file.sh" "test_name" "100" "3" "passed"

  assert_same "1" "${#_BASHUNIT_REPORTS_TEST_NAMES[@]}"
}

function test_add_test_tracks_when_html_report_enabled() {
  BASHUNIT_REPORT_HTML="report.html"

  bashunit::reports::add_test "file.sh" "test_name" "100" "3" "passed"

  assert_same "1" "${#_BASHUNIT_REPORTS_TEST_NAMES[@]}"
}

function test_add_test_tracks_when_gha_log_enabled() {
  BASHUNIT_LOG_GHA="gha.log"

  bashunit::reports::add_test "file.sh" "test_name" "100" "3" "passed"

  assert_same "1" "${#_BASHUNIT_REPORTS_TEST_NAMES[@]}"
}

function test_add_test_populates_all_arrays() {
  BASHUNIT_LOG_JUNIT="report.xml"

  bashunit::reports::add_test "my_file.sh" "my_test_name" "250" "5" "failed" "expected X got Y"

  assert_same "my_file.sh" "${_BASHUNIT_REPORTS_TEST_FILES[0]}"
  assert_same "my_test_name" "${_BASHUNIT_REPORTS_TEST_NAMES[0]}"
  assert_same "failed" "${_BASHUNIT_REPORTS_TEST_STATUSES[0]}"
  assert_same "250" "${_BASHUNIT_REPORTS_TEST_DURATIONS[0]}"
  assert_same "5" "${_BASHUNIT_REPORTS_TEST_ASSERTIONS[0]}"
  assert_same "expected X got Y" "${_BASHUNIT_REPORTS_TEST_FAILURES[0]}"
}

function test_add_test_tracks_when_tap_report_enabled() {
  BASHUNIT_REPORT_TAP="report.tap"

  bashunit::reports::add_test "file.sh" "test_name" "100" "3" "passed"

  assert_same "1" "${#_BASHUNIT_REPORTS_TEST_NAMES[@]}"
}
