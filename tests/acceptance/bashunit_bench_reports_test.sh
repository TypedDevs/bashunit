#!/usr/bin/env bash

# `bashunit bench` printed a table and threw it away: nothing to store as a CI
# artifact, nothing to chart, nothing for a later run to compare against.

# The tests only read the reports, so each format runs once.
function set_up_before_script() {
  FIXTURE_DIR="$(bashunit::temp_dir)"
  FIXTURE="$FIXTURE_DIR/sample_bench.sh"
  cat >"$FIXTURE" <<'BENCH'
#!/usr/bin/env bash

# The markers live on ONE line: parse_annotations reads the single line above
# the definition.
# @revs=2 @its=2
function bench_fast() { :; }

# @its=1 @max_ms=1
function bench_slow() { sleep 0.05; }
BENCH
  JQ_AVAILABLE=false
  { command -v jq >/dev/null 2>&1 && JQ_AVAILABLE=true; } || true

  JSON_REPORT="$(bashunit::temp_file)"
  JSON_CONSOLE=$(NO_COLOR=1 ./bashunit bench --report-json "$JSON_REPORT" "$FIXTURE" 2>&1) || true
  JUNIT_REPORT="$(bashunit::temp_file)"
  ./bashunit bench --report-junit "$JUNIT_REPORT" "$FIXTURE" >/dev/null 2>&1 || true
}

function test_report_json_is_valid_and_lists_every_benchmark_once() {
  if [ "$JQ_AVAILABLE" = false ]; then bashunit::skip "jq required"; return; fi
  assert_successful_code "$(jq empty "$JSON_REPORT" 2>&1)"
  assert_same "2" "$(jq '.benchmarks | length' "$JSON_REPORT")"
  assert_same "1" "$(jq '[.benchmarks[] | select(.function == "bench_fast")] | length' "$JSON_REPORT")"
}

function test_report_json_carries_the_revs_its_and_timings() {
  if [ "$JQ_AVAILABLE" = false ]; then bashunit::skip "jq required"; return; fi
  assert_same "2" "$(jq -r '.benchmarks[] | select(.function == "bench_fast") | .revs' "$JSON_REPORT")"
  assert_same "2" "$(jq -r '.benchmarks[] | select(.function == "bench_fast") | .its' "$JSON_REPORT")"
  assert_same "2" \
    "$(jq -r '.benchmarks[] | select(.function == "bench_fast") | .iterations_ms | length' "$JSON_REPORT")"
  assert_not_empty "$(jq -r '.benchmarks[] | select(.function == "bench_fast") | .average_ms' "$JSON_REPORT")"
  assert_not_empty "$(jq -r '.benchmarks[] | select(.function == "bench_fast") | .min_ms' "$JSON_REPORT")"
  assert_not_empty "$(jq -r '.benchmarks[] | select(.function == "bench_fast") | .max_ms' "$JSON_REPORT")"
  assert_not_empty "$(jq -r '.benchmarks[] | select(.function == "bench_fast") | .median_ms' "$JSON_REPORT")"
}

function test_report_json_carries_the_threshold_and_its_verdict() {
  if [ "$JQ_AVAILABLE" = false ]; then bashunit::skip "jq required"; return; fi
  assert_same "1" "$(jq -r '.benchmarks[] | select(.function == "bench_slow") | .threshold_ms' "$JSON_REPORT")"
  assert_same "false" "$(jq -r '.benchmarks[] | select(.function == "bench_slow") | .within_threshold' "$JSON_REPORT")"
  assert_same "null" "$(jq -r '.benchmarks[] | select(.function == "bench_fast") | .threshold_ms' "$JSON_REPORT")"
}

function test_report_json_carries_run_level_metadata() {
  if [ "$JQ_AVAILABLE" = false ]; then bashunit::skip "jq required"; return; fi
  assert_not_empty "$(jq -r '.run.timestamp' "$JSON_REPORT")"
  assert_not_empty "$(jq -r '.run.duration_ms' "$JSON_REPORT")"
  assert_not_empty "$(jq -r '.run.bashunit_version' "$JSON_REPORT")"
  assert_not_empty "$(jq -r '.run.bash_version' "$JSON_REPORT")"
  assert_not_empty "$(jq -r '.run.os' "$JSON_REPORT")"
}

function test_the_reported_average_matches_the_console() {
  if [ "$JQ_AVAILABLE" = false ]; then bashunit::skip "jq required"; return; fi
  local reported
  reported="$(jq -r '.benchmarks[] | select(.function == "bench_slow") | .average_ms' "$JSON_REPORT")"
  assert_contains "$reported" "$JSON_CONSOLE"
}

function test_report_junit_produces_a_testsuite_per_run() {
  local xml
  xml="$(cat "$JUNIT_REPORT")"
  assert_contains '<?xml version="1.0" encoding="UTF-8"?>' "$xml"
  assert_contains "<testsuites" "$xml"
  assert_contains 'tests="2"' "$xml"
  assert_contains 'name="Bench fast"' "$xml"
}

function test_report_junit_escapes_the_path_of_a_benchmark() {
  local dir
  dir="$(bashunit::temp_dir)"
  mkdir "$dir/a&b"
  cp "$FIXTURE" "$dir/a&b/x_bench.sh"

  ./bashunit bench --report-junit "$dir/out.xml" "$dir/a&b/x_bench.sh" >/dev/null 2>&1 || true

  assert_file_contains "$dir/out.xml" 'a&amp;b.x_bench" name="Bench fast" file="'
  assert_file_not_contains "$dir/out.xml" "a&b"
}

# A benchmark over its @max_ms is the failure a CI reporter must show.
function test_report_junit_marks_a_benchmark_over_its_threshold_as_failed() {
  local xml
  xml="$(cat "$JUNIT_REPORT")"
  assert_contains 'failures="1"' "$xml"
  assert_contains "<failure" "$xml"
}

function test_an_unwritable_report_path_fails_fast() {
  local ec=0
  local output
  output=$(./bashunit bench --report-json /nope/does/not/exist/r.json "$FIXTURE" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "cannot be written" "$output"
}

# A directory satisfies both `-e` and `-w`, so it passed the writability check
# and the run continued to the writer, which failed with a raw bash message
# naming a bashunit source file -- and the run still exited 0. A CI job
# publishing that report would find no file and nothing red to explain it
# (#1177).
function test_a_report_path_that_is_a_directory_fails_fast() {
  local dir
  dir="$(bashunit::temp_dir)"

  local ec=0
  local output
  output=$(./bashunit bench --report-json "$dir" "$FIXTURE" 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "is a directory" "$output"
}

function test_the_flags_are_advertised_by_bench_help() {
  local output
  output=$(./bashunit bench --help 2>&1)

  assert_contains "--report-json" "$output"
  assert_contains "--report-junit" "$output"
}
