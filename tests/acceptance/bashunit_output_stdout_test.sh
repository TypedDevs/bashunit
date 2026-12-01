#!/usr/bin/env bash

# --output sends a machine-readable report to stdout instead of the human
# console rendering, so a pipeline can consume the result without a temp file.

function set_up_before_script() {
  TEST_ENV_FILE="tests/acceptance/fixtures/.env.default"
  FIXTURE="tests/acceptance/fixtures/test_bashunit_report_json.sh"
  PASSING="tests/acceptance/fixtures/test_bashunit_when_a_test_passes.sh"
  JQ_AVAILABLE=false
  # `|| true` so a jq-less box means "skip", not "hook failed" (#836)
  { command -v jq >/dev/null 2>&1 && JQ_AVAILABLE=true; } || true

  # Several tests check different parts of the same sequential run.
  JSON_STDOUT=$(./bashunit --no-parallel --env "$TEST_ENV_FILE" --output json "$FIXTURE" 2>/dev/null || true)
  JUNIT_STDOUT=$(./bashunit --no-parallel --env "$TEST_ENV_FILE" --output junit "$FIXTURE" 2>/dev/null || true)
}

function test_completed_json_runs_report_the_outcome_in_both_channels() {
  local report output code=0
  report=$(bashunit::temp_file)
  output=$(./bashunit --no-parallel --env "$TEST_ENV_FILE" --output json --report-json "$report" "$PASSING")
  assert_contains '"outcome": "passed"' "$output"
  assert_same "$output" "$(cat "$report")"
  output=$(./bashunit --parallel --env "$TEST_ENV_FILE" --output json --report-json "$report" "$FIXTURE") || code=$?
  assert_same 1 "$code"
  assert_contains '"outcome": "tests_failed"' "$output"
  assert_same "$output" "$(cat "$report")"
}

function test_json_outcome_includes_the_coverage_threshold_in_both_channels() {
  local report output code=0
  local fixtures=tests/acceptance/fixtures
  report=$(bashunit::temp_file)
  output=$(./bashunit --no-parallel --env "$TEST_ENV_FILE" --output json --report-json "$report" \
    --coverage --no-coverage-report --coverage-min 100 --coverage-paths "$fixtures/coverage_engine_source.sh" \
    "$fixtures/test_coverage_engine.sh" 2>/dev/null) || code=$?
  assert_same 1 "$code"
  assert_contains '"failed": 0' "$output"
  assert_contains '"outcome": "tests_failed"' "$output"
  assert_same "$output" "$(cat "$report")"
}

function test_json_outcome_keeps_verbose_output_and_replay_notices_off_stdout() {
  local output errors cache
  errors=$(bashunit::temp_file)
  cache=$(bashunit::temp_dir)
  output=$(BASHUNIT_RERUN_CACHE_DIR="$cache" ./bashunit --env "$TEST_ENV_FILE" \
    --verbose --rerun-failed --output json "$PASSING" 2>"$errors")
  assert_same '{' "${output%%$'\n'*}"
  assert_not_contains 'Total files:' "$output"
  assert_contains 'No previously failing tests recorded' "$(cat "$errors")"
}

function test_json_snapshot_notices_leave_stdout_for_the_report() {
  local dir errors output flag
  dir=$(bashunit::temp_dir)
  errors=$(bashunit::temp_file)
  cp "$PASSING" "$dir/passing_test.sh"
  for flag in --snapshot-report-unused --snapshot-prune; do
    output=$(./bashunit --env "$TEST_ENV_FILE" --output json "$flag" "$dir/passing_test.sh" 2>"$errors")
    assert_same '{' "${output%%$'\n'*}"
    assert_contains 'No unused snapshots.' "$(cat "$errors")"
  done
}

function test_json_run_without_a_path_emits_a_usage_diagnostic() {
  local errors output code=0
  errors=$(bashunit::temp_file)
  output=$(./bashunit --env "$TEST_ENV_FILE" --output json 2>"$errors") || code=$?
  assert_same 1 "$code"
  assert_contains 'invalid_arguments' "$output"
  assert_not_contains 'Usage: bashunit' "$output"
  assert_contains 'At least one file path is required' "$(cat "$errors")"
}

function test_empty_json_runs_report_the_selection_with_either_exit_policy() {
  local output code=0
  output=$(./bashunit --env "$TEST_ENV_FILE" --output json --filter absent "$PASSING") || code=$?
  assert_same 1 "$code"
  assert_contains '"outcome": "no_tests_selected"' "$output"
  code=0
  output=$(./bashunit --env "$TEST_ENV_FILE" --output json --pass-with-no-tests --filter absent "$PASSING") || code=$?
  assert_same 0 "$code"
  assert_contains '"outcome": "no_tests_selected"' "$output"
}

function test_output_json_emits_a_valid_json_document_on_stdout() {
  if [ "$JQ_AVAILABLE" = false ]; then bashunit::skip "jq required"; return; fi
  local stdout="$JSON_STDOUT"

  assert_successful_code "$(printf '%s' "$stdout" | jq empty 2>&1)"
  assert_same "2" "$(printf '%s' "$stdout" | jq '.summary.total')"
  assert_same "1" "$(printf '%s' "$stdout" | jq '.summary.failed')"
}

function test_output_json_stdout_carries_no_console_decoration() {
  local stdout="$JSON_STDOUT"

  assert_not_contains "Running" "$stdout"
  assert_not_contains "Tests:" "$stdout"
  assert_not_contains "Time:" "$stdout"
}

function test_output_junit_emits_xml_on_stdout() {
  local stdout="$JUNIT_STDOUT"

  assert_contains "<?xml" "$stdout"
  assert_contains "<testsuites" "$stdout"
  assert_contains 'tests="2"' "$stdout"
}

function test_output_json_and_report_json_produce_both() {
  if [ "$JQ_AVAILABLE" = false ]; then bashunit::skip "jq required"; return; fi
  local report stdout
  report="$(bashunit::temp_file)"
  stdout=$(./bashunit --no-parallel --env "$TEST_ENV_FILE" \
    --output json --report-json "$report" "$FIXTURE" 2>/dev/null || true)

  assert_successful_code "$(printf '%s' "$stdout" | jq empty 2>&1)"
  assert_successful_code "$(jq empty "$report" 2>&1)"
}

function test_output_text_renders_the_same_as_no_flag() {
  local with_flag without_flag
  with_flag=$(./bashunit --no-parallel --env "$TEST_ENV_FILE" --output text "$PASSING" 2>&1 | tr -d '0-9')
  without_flag=$(./bashunit --no-parallel --env "$TEST_ENV_FILE" "$PASSING" 2>&1 | tr -d '0-9')

  assert_same "$without_flag" "$with_flag"
}

# The parallel spinner draws on stdout and is erased with a "\r  \r" once the
# aggregation ends, which would land in front of the XML declaration.
function test_output_junit_starts_with_the_xml_declaration_under_parallel() {
  # No `| head -1`: under --strict the pipe closes early and SIGPIPEs the run.
  local output
  output=$(./bashunit --parallel --env "$TEST_ENV_FILE" --output junit "$FIXTURE" 2>/dev/null || true)

  assert_same '<?xml version="1.0" encoding="UTF-8"?>' "${output%%$'\n'*}"
}

# The guard above only ever covered `--parallel`, and parallel is *not* the
# default. Sequential emitted a blank line between a file's tests and the next,
# which landed in front of the document: `bashunit --output junit` -- the plain
# documented command -- produced XML no parser accepts.
function test_output_junit_starts_with_the_xml_declaration_sequentially() {
  assert_same '<?xml version="1.0" encoding="UTF-8"?>' "${JUNIT_STDOUT%%$'\n'*}"
}

# Asserting the first line is not the same as asserting a parser accepts it.
function test_output_junit_is_well_formed_xml() {
  if ! command -v xmllint >/dev/null 2>&1; then
    bashunit::skip "xmllint required" && return
  fi
  local file
  file="$(bashunit::temp_file)"
  printf '%s\n' "$JUNIT_STDOUT" >"$file"

  local errors
  errors=$(xmllint --noout "$file" 2>&1) || true

  assert_empty "$errors"
}

# JSON tolerates leading whitespace, so `jq` accepted the same stray byte and
# the defect stayed invisible on that side. Assert the document starts where it
# should rather than only that it parses.
function test_output_json_starts_with_the_document_sequentially() {
  assert_same "{" "${JSON_STDOUT%%$'\n'*}"
}

# Regression guard for #1004: the rows are collected inside the per-test worker,
# so a parallel run used to report zero tests.
function test_output_json_reports_every_test_under_parallel() {
  if [ "$JQ_AVAILABLE" = false ]; then bashunit::skip "jq required"; return; fi
  local stdout
  stdout=$(./bashunit --parallel --env "$TEST_ENV_FILE" --output json "$FIXTURE" 2>/dev/null || true)

  assert_successful_code "$(printf '%s' "$stdout" | jq empty 2>&1)"
  assert_same "2" "$(printf '%s' "$stdout" | jq '.summary.total')"
}

function test_output_json_keeps_the_failing_exit_code() {
  local ec=0
  ./bashunit --no-parallel --env "$TEST_ENV_FILE" --output json "$FIXTURE" >/dev/null 2>&1 || ec=$?

  assert_general_error "" "" "$ec"
}

function test_output_json_keeps_the_passing_exit_code() {
  local ec=0
  ./bashunit --no-parallel --env "$TEST_ENV_FILE" --output json "$PASSING" >/dev/null 2>&1 || ec=$?

  assert_successful_code "" "" "$ec"
}

function test_unknown_output_format_lists_the_supported_ones() {
  local ec=0
  local output
  output=$(./bashunit --env "$TEST_ENV_FILE" --output jsonn "$PASSING" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "text, tap, json, junit" "$output"
}

# An empty selection under --parallel used to print `No tests found` onto
# stdout before the document, which is the one thing --output promises it will
# not do. `--pass-with-no-tests` exists because an empty selection is a routine
# CI state -- an unpopulated shard, a changed-files run that touched nothing --
# so this is the case a pipeline is most likely to meet.
function test_output_junit_is_well_formed_when_parallel_selects_no_tests() {
  local empty_dir
  empty_dir="$(bashunit::temp_dir empty_selection_junit)"

  local output
  output=$(./bashunit --parallel --env "$TEST_ENV_FILE" --output junit \
    --pass-with-no-tests "$empty_dir" 2>/dev/null || true)

  assert_same '<?xml version="1.0" encoding="UTF-8"?>' "${output%%$'\n'*}"
}

function test_output_json_is_valid_when_parallel_selects_no_tests() {
  if [ "$JQ_AVAILABLE" = false ]; then bashunit::skip "jq required"; return; fi
  local empty_dir
  empty_dir="$(bashunit::temp_dir empty_selection_json)"

  local stdout
  stdout=$(./bashunit --parallel --env "$TEST_ENV_FILE" --output json \
    --pass-with-no-tests "$empty_dir" 2>/dev/null || true)

  assert_successful_code "$(printf '%s' "$stdout" | jq empty 2>&1)"
  assert_same "0" "$(printf '%s' "$stdout" | jq '.summary.total')"
}

# The console rendering of the same run: one notice, as sequential gives.
function test_an_empty_parallel_run_reports_no_tests_found_once() {
  local empty_dir
  empty_dir="$(bashunit::temp_dir empty_selection_console)"

  local output
  output=$(./bashunit --parallel --env "$TEST_ENV_FILE" "$empty_dir" 2>&1 || true)

  assert_same "1" "$(printf '%s\n' "$output" | grep -c 'No tests found')"
}

# The blank line printed after a file's tear_down_after_script is console
# decoration, and it went to stdout ahead of the document. JSON tolerates
# leading whitespace so only the XML showed it, but the stray byte was in both.
# An ordinary lifecycle hook is enough -- the hook does not have to fail.
function test_output_junit_is_well_formed_with_a_tear_down_after_script() {
  local dir
  dir="$(bashunit::temp_dir junit_tear_down)"
  {
    echo 'function test_ok() { assert_true true; }'
    echo 'function tear_down_after_script() { :; }'
  } >"$dir/td_test.sh"

  local output
  output=$(./bashunit --no-parallel --env "$TEST_ENV_FILE" --output junit "$dir/td_test.sh" 2>/dev/null || true)

  assert_same '<?xml version="1.0" encoding="UTF-8"?>' "${output%%$'\n'*}"
}

function test_output_json_is_valid_when_a_file_has_duplicate_test_functions() {
  if [ "$JQ_AVAILABLE" = false ]; then bashunit::skip "jq required"; return; fi
  local dir fn
  dir="$(bashunit::temp_dir dup_json)"
  fn="test_same_name"
  {
    printf 'function %s() { assert_true true; }\n' "$fn"
    printf 'function %s() { assert_true true; }\n' "$fn"
  } >"$dir/dup_test.sh"

  local stdout
  stdout=$(./bashunit --no-parallel --env "$TEST_ENV_FILE" --output json "$dir/dup_test.sh" 2>/dev/null || true)

  assert_successful_code "$(printf '%s' "$stdout" | jq empty 2>&1)"
}

function test_output_json_is_valid_when_a_parallel_worker_writes_stderr() {
  if [ "$JQ_AVAILABLE" = false ]; then bashunit::skip "jq required"; return; fi
  local dir
  dir="$(bashunit::temp_dir worker_stderr_json)"
  {
    printf 'function %s() { return 1; }\n' "set_up"
    printf 'function %s() { assert_true true; }\n' "test_needs_set_up"
  } >"$dir/hook_test.sh"

  local stdout
  stdout=$(./bashunit --parallel --env "$TEST_ENV_FILE" --output json "$dir/hook_test.sh" 2>/dev/null || true)

  assert_successful_code "$(printf '%s' "$stdout" | jq empty 2>&1)"
}

function test_the_duplicate_function_abort_is_reported_on_stderr() {
  local dir fn
  dir="$(bashunit::temp_dir dup_stderr)"
  fn="test_same_name_again"
  {
    printf 'function %s() { assert_true true; }\n' "$fn"
    printf 'function %s() { assert_true true; }\n' "$fn"
  } >"$dir/dup2_test.sh"

  local stderr
  stderr=$(./bashunit --no-parallel --env "$TEST_ENV_FILE" "$dir/dup2_test.sh" 2>&1 >/dev/null || true)

  assert_contains "Duplicate test functions found" "$stderr"
}

function test_output_json_reports_unknown_options_in_either_flag_order() {
  if [ "$JQ_AVAILABLE" = false ]; then bashunit::skip "jq required"; return; fi
  local stderr_file stdout code=0
  stderr_file=$(bashunit::temp_file)
  stdout=$(./bashunit --no-color --joobs 2 --output json 2>"$stderr_file") || code=$?
  assert_same 1 "$code"
  assert_same invalid_arguments "$(jq -r '.outcome' <<<"$stdout")"
  assert_same "$(cat "$stderr_file")" "$(jq -r '.diagnostic' <<<"$stdout")"
  code=0
  stdout=$(./bashunit --no-color --output json --joobs 2 2>"$stderr_file") || code=$?
  assert_same 1 "$code"
  assert_same invalid_arguments "$(jq -r '.outcome' <<<"$stdout")"
  assert_contains '--joobs' "$(jq -r '.diagnostic' <<<"$stdout")"
}

function test_output_json_reports_invalid_values_and_missing_values() {
  if [ "$JQ_AVAILABLE" = false ]; then bashunit::skip "jq required"; return; fi
  local stderr_file stdout code=0
  stderr_file=$(bashunit::temp_file)
  stdout=$(./bashunit --output json --jobs invalid 2>"$stderr_file") || code=$?
  assert_same 1 "$code"
  assert_same invalid_arguments "$(jq -r '.outcome' <<<"$stdout")"
  assert_contains '--jobs' "$(jq -r '.diagnostic' <<<"$stdout")"
  code=0
  stdout=$(./bashunit --output json --filter 2>"$stderr_file") || code=$?
  assert_same 1 "$code"
  assert_same invalid_arguments "$(jq -r '.outcome' <<<"$stdout")"
  assert_contains '--filter' "$(jq -r '.diagnostic' <<<"$stdout")"
  assert_not_contains 'unbound variable' "$(cat "$stderr_file")"
}

function test_argument_errors_respect_final_format_and_option_values() {
  local stdout stderr_file
  stderr_file=$(bashunit::temp_file)
  stdout=$(./bashunit --joobs --output json --output text 2>"$stderr_file") || true
  assert_empty "$stdout"
  stdout=$(./bashunit --filter --output --joobs json 2>"$stderr_file") || true
  assert_empty "$stdout"
  stdout=$(./bashunit --output json --list --joobs 2>"$stderr_file") || true
  assert_empty "$stdout"
  stdout=$(./bashunit bench --output json --joobs 2>"$stderr_file") || true
  assert_empty "$stdout"
  stdout=$(BASHUNIT_OUTPUT_FORMAT=json ./bashunit --no-color --joobs 2>"$stderr_file") || true
  assert_contains 'invalid_arguments' "$stdout"
}

# @data_provider provide_invalid_json_arguments
function test_output_json_reports_selection_and_configuration_errors() {
  if [ "$JQ_AVAILABLE" = false ]; then bashunit::skip "jq required"; return; fi
  local stderr_file stdout code=0
  stderr_file=$(bashunit::temp_file)
  stdout=$(./bashunit --no-color --output json "$1" "$2" 2>"$stderr_file") || code=$?
  assert_same 1 "$code"
  assert_same invalid_arguments "$(jq -r '.outcome' <<<"$stdout")"
  assert_same "$(cat "$stderr_file")" "$(jq -r '.diagnostic' <<<"$stdout")"
}

function provide_invalid_json_arguments() {
  printf '%s\n' '--id malformed' '--shard bad' '--suite __missing_json_suite__' \
    '--env __missing_json_bootstrap__' '--jobs invalid'
}
