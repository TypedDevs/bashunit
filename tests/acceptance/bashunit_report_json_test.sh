#!/usr/bin/env bash

function set_up_before_script() {
  TEST_ENV_FILE="tests/acceptance/fixtures/.env.default"
  FIXTURE="tests/acceptance/fixtures/test_bashunit_report_json.sh"
  JQ_AVAILABLE=false
  # `|| true` so a jq-less box means "skip", not "hook failed" (#836)
  { command -v jq >/dev/null 2>&1 && JQ_AVAILABLE=true; } || true
}

function test_report_json_writes_valid_json_with_correct_counts() {
  if [ "$JQ_AVAILABLE" = false ]; then bashunit::skip "jq required"; return; fi
  local report
  report="$(mktemp)"
  ./bashunit --no-parallel --env "$TEST_ENV_FILE" --report-json "$report" "$FIXTURE" >/dev/null 2>&1 || true

  assert_successful_code "$(jq empty "$report" 2>&1)"
  assert_same "2" "$(jq '.summary.total' "$report")"
  assert_same "1" "$(jq '.summary.passed' "$report")"
  assert_same "1" "$(jq '.summary.failed' "$report")"
  rm -f "$report"
}

function test_report_json_escapes_special_characters_in_messages() {
  if [ "$JQ_AVAILABLE" = false ]; then bashunit::skip "jq required"; return; fi
  local report
  report="$(mktemp)"
  ./bashunit --no-parallel --env "$TEST_ENV_FILE" --report-json "$report" "$FIXTURE" >/dev/null 2>&1 || true

  # A double quote inside the failure message must round-trip as valid JSON.
  local message
  message="$(jq -r '.tests[] | select(.status == "failed") | .message' "$report")"
  assert_contains 'a"b' "$message"
  rm -f "$report"
}

function test_report_json_is_valid_json_under_parallel() {
  if [ "$JQ_AVAILABLE" = false ]; then bashunit::skip "jq required"; return; fi
  local report
  report="$(mktemp)"
  ./bashunit --parallel --env "$TEST_ENV_FILE" --report-json "$report" "$FIXTURE" >/dev/null 2>&1 || true

  assert_successful_code "$(jq empty "$report" 2>&1)"
  rm -f "$report"
}

function test_report_json_is_not_written_without_the_flag() {
  local report
  report="$(mktemp)"
  rm -f "$report"
  ./bashunit --no-parallel --env "$TEST_ENV_FILE" "$FIXTURE" >/dev/null 2>&1 || true

  assert_file_not_exists "$report"
}

# A file-level hook failure is recorded by the parent, not by a worker. Under
# --parallel `add_test` spools the row *and* fills the parent's arrays, and
# `load_spooled` then replayed the spool into those same arrays -- so the report
# counted the failure twice and listed the test twice, while the console
# summary of the same run said one. The console was right.
function test_report_json_counts_a_hook_failure_once_under_parallel() {
  if [ "$JQ_AVAILABLE" = false ]; then bashunit::skip "jq required"; return; fi
  local dir report
  dir="$(bashunit::temp_dir dup_hook_report)"
  report="$dir/r.json"
  {
    printf 'function %s() { return 1; }\n' "set_up_before_script"
    printf 'function %s() { assert_true true; }\n' "test_never_runs"
  } >"$dir/hook_test.sh"

  ./bashunit --parallel --env "$TEST_ENV_FILE" --report-json "$report" \
    "$dir/hook_test.sh" >/dev/null 2>&1 || true

  assert_same "1" "$(jq '.summary.total' "$report")"
  assert_same "1" "$(jq '.summary.failed' "$report")"
  assert_same "1" "$(jq '.tests | length' "$report")"
}

# The same run's console summary and its report must agree.
function test_report_json_matches_the_console_summary_under_parallel() {
  if [ "$JQ_AVAILABLE" = false ]; then bashunit::skip "jq required"; return; fi
  local dir report output
  dir="$(bashunit::temp_dir report_console_parity)"
  report="$dir/r.json"
  {
    printf 'function %s() { assert_true true; }\n' "test_ok"
    printf 'function %s() { return 1; }\n' "tear_down_after_script"
  } >"$dir/td_test.sh"

  output=$(./bashunit --parallel --env "$TEST_ENV_FILE" --report-json "$report" \
    "$dir/td_test.sh" 2>&1) || true

  # Console says "1 passed, 1 failed, 2 total"; the report must say the same.
  assert_same "2" "$(jq '.summary.total' "$report")"
  assert_same "1" "$(jq '.summary.failed' "$report")"
  assert_contains "2 total" "$output"
}

# @data_provider provide_json_id_modes
function test_json_reports_keep_function_ids_in_both_channels() {
  if [ "$JQ_AVAILABLE" = false ]; then bashunit::skip "jq required"; return; fi
  local mode="$1" dir report output failed_id replay code=0
  dir="$(bashunit::temp_dir json_ids)"
  report="$dir/results.json"
  output="$(./bashunit "$mode" --env "$TEST_ENV_FILE" --output json --report-json "$report" "$FIXTURE")" || true

  failed_id=$(jq -r '.tests[] | select(.status == "failed") | .id' <<<"$output")
  assert_same "$FIXTURE::test_json_fail_with_quote" "$failed_id"
  replay=$(./bashunit "$mode" --env "$TEST_ENV_FILE" --output json --id "$failed_id") || code=$?
  assert_same 1 "$code"
  assert_same "$failed_id" "$(jq -r '.tests[].id' <<<"$replay")"
  assert_same "$FIXTURE::test_json_pass" "$(jq -r '.tests[] | select(.status == "passed") | .id' "$report")"
}

function provide_json_id_modes() {
  printf '%s\n' '--no-parallel' '--parallel'
}

# @data_provider provide_json_id_modes
function test_json_ids_preserve_paths_provider_rows_and_hook_boundaries() {
  if [ "$JQ_AVAILABLE" = false ]; then bashunit::skip "jq required"; return; fi
  local mode="$1" dir first second report listing
  dir="$(bashunit::temp_dir json_identity)"
  first="$dir/first file's.sh"
  second="$dir/second.sh"
  report="$dir/results.json"
  {
    printf '%s\n' 'provide_identity_rows() { printf "%s\n" one two; }'
    printf '%s\n' '# @data_provider provide_identity_rows'
    printf 'function %s() { assert_not_empty "$1"; }\n' test_identity_provider
    printf 'function %s() { return 1; }\n' tear_down_after_script
  } >"$first"
  cp "$first" "$second"

  listing="$(./bashunit --env "$TEST_ENV_FILE" --list --list-format json "$first" "$second")"
  ./bashunit "$mode" --env "$TEST_ENV_FILE" --report-json "$report" "$first" "$second" >/dev/null || true
  assert_same "$first::test_identity_provider" "$(printf '%s' "$listing" | jq -r '.tests[0].id')"
  assert_same "$second::test_identity_provider" "$(jq -r '.tests[1].id' <<<"$listing")"
  local matches
  matches=$(jq -s '
    ([.[0].tests[] | select(has("id")) | .id] | sort) == ([.[1].tests[].id | ., .] | sort)
  ' "$report" - <<<"$listing")
  assert_same true "$matches"
  assert_same "2" "$(jq '[.tests[] | select(.status == "failed" and (has("id") | not))] | length' "$report")"
}

# @data_provider provide_json_id_modes
function test_json_ids_round_trip_control_characters_in_paths() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Windows filenames cannot contain control characters"
    return
  fi
  if [ "$JQ_AVAILABLE" = false ]; then bashunit::skip "jq required"; return; fi
  local mode="$1" dir fixture report listing id output replay code=0
  dir="$(bashunit::temp_dir json_control_identity)"
  fixture="$dir/"$'\007\033[31m'"control_test.sh"
  report="$dir/results.json"
  printf 'function %s() { assert_same x y; }\n' test_json_control_identity >"$fixture"

  listing=$(./bashunit --env "$TEST_ENV_FILE" --list --list-format json --id "$fixture::test_json_control_identity")
  id=$(jq -r '.tests[0].id' <<<"$listing")
  assert_same "$fixture::test_json_control_identity" "$id"

  output=$(./bashunit "$mode" --env "$TEST_ENV_FILE" --output json --report-json "$report" \
    --id "$fixture::test_json_control_identity") || true
  assert_same "$id" "$(jq -r '.tests[0].id' <<<"$output")"
  assert_same "$fixture" "$(jq -r '.tests[0].failure_location.file' <<<"$output")"
  assert_same 1 "$(jq '.tests[0].failure_location.line' <<<"$output")"
  assert_same "$id" "$(jq -r '.tests[0].id' "$report")"
  replay=$(./bashunit "$mode" --env "$TEST_ENV_FILE" --output json --id "$id" 2>&1) || code=$?
  assert_same 1 "$code"
  assert_same 1 "$(jq '.summary.failed' <<<"$replay")"
  assert_same "$id" "$(jq -r '.tests[0].id' <<<"$replay")"
}

# @data_provider provide_json_id_modes
function test_json_failure_locations_follow_the_first_assertion_in_the_test_body() {
  if [ "$JQ_AVAILABLE" = false ]; then bashunit::skip "jq required"; return; fi
  local mode="$1" dir fixture report output
  dir="$(bashunit::temp_dir json_failure_location)"
  fixture="$dir/failure location.sh"
  report="$dir/results.json"
  printf '%s\n' \
    'test_json_location_direct() {' \
    '  assert_same yes no' \
    '}' \
    'location_helper() { assert_same x y; }' \
    'test_json_location_helper() {' \
    '  location_helper' \
    '}' \
    'test_json_location_capture() {' \
    '  assert_assertion_fails assert_same captured ignored' \
    '  assert_same first actual' \
    '  assert_same later actual' \
    '}' \
    'location_once_helper() { bashunit::assert_once; assert_same one two; }' \
    'test_json_location_once() {' \
    '  location_once_helper' \
    '  assert_same ok ok' \
    '}' \
    'test_json_location_passes() { assert_same ok ok; }' \
    'test_json_location_runtime() { return 1; }' >"$fixture"
  output=$(./bashunit "$mode" --run-all --env "$TEST_ENV_FILE" --output json --report-json "$report" "$fixture") || true
  local document
  for document in "$output" "$(cat "$report")"; do
    assert_same '2,6,10,15' "$(jq -r '[.tests[] | select(.status == "failed" and .failure_location != null) |
      .failure_location.line] | sort | join(",")' <<<"$document")"
    assert_same "$fixture" "$(jq -r '[.tests[].failure_location | values | .file] | unique[]' <<<"$document")"
    assert_same true "$(jq '[.tests[].failure_location | values | (.line | type) == "number"] |
      all' <<<"$document")"
    assert_same true "$(jq '[.tests[] | select(.id | endswith("::test_json_location_runtime") or
      endswith("::test_json_location_passes")) |
      (has("failure_location") and .failure_location == null)] | all' <<<"$document")"
  done
}

function test_json_failure_location_points_to_the_mismatched_snapshot_assertion() {
  local dir fixture output code=0
  dir=$(bashunit::temp_dir json_snapshot_line)
  fixture="$dir/location_test.sh"
  printf '%s\n' 'test_json_snapshot_line() {' '  assert_match_snapshot "$SNAPSHOT_VALUE"' '}' >"$fixture"
  SNAPSHOT_VALUE=before ./bashunit --env "$TEST_ENV_FILE" "$fixture" >/dev/null
  output=$(SNAPSHOT_VALUE=after ./bashunit --env "$TEST_ENV_FILE" --output json "$fixture") || code=$?
  assert_same 1 "$code"
  assert_contains "\"file\": \"$fixture\", \"line\": 2" "$output"
}
