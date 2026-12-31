#!/usr/bin/env bash
set -euo pipefail

# The rows of a report come from the workers, whose variables are lost when they end.
FIXTURE=tests/acceptance/fixtures/parallel_reports/mixed.sh

function report_counts() { # $1 = extra flags -> "junit_total tap_plan json_total"
  local dir junit tap json
  dir=$(bashunit::temp_dir)
  junit="$dir/r.xml"; tap="$dir/r.tap"; json="$dir/r.json"

  # shellcheck disable=SC2086
  NO_COLOR=1 ./bashunit --skip-env-file $1 \
    --report-junit "$junit" --report-tap "$tap" --report-json "$json" \
    "$FIXTURE" >/dev/null 2>&1 || true

  printf '%s %s %s' \
    "$("$GREP" -o 'tests="[0-9]*"' "$junit" | head -1)" \
    "$("$GREP" -m1 -o '^1\.\.[0-9]*' "$tap")" \
    "$("$GREP" -o '"total": *[0-9]*' "$json" | head -1)"
}

function test_parallel_reports_match_sequential() {
  assert_same "$(report_counts '--no-parallel')" "$(report_counts '--parallel')"
}

function test_parallel_reports_are_not_empty() {
  local counts
  counts=$(report_counts '--parallel')

  assert_not_contains 'tests="0"' "$counts"
  assert_not_contains '1..0' "$counts"
}

# The details of a failure are in other arrays than the rows.
function html_failure_detail() { # $1 = extra flags -> "<h2> count, message count"
  local dir html
  dir=$(bashunit::temp_dir)
  html="$dir/r.html"

  # shellcheck disable=SC2086
  NO_COLOR=1 ./bashunit --skip-env-file $1 --report-html "$html" "$FIXTURE" >/dev/null 2>&1 || true

  printf '%s %s' \
    "$("$GREP" -c '<h2>Failures</h2>' "$html" || true)" \
    "$("$GREP" -c 'Expected' "$html" || true)"
}

function test_the_html_failure_section_survives_parallel() {
  assert_same "$(html_failure_detail '--no-parallel')" "$(html_failure_detail '--parallel')"
}

# Two reports without the section would be equal too.
function test_the_html_failure_section_is_not_empty_in_parallel() {
  local detail
  detail=$(html_failure_detail '--parallel')

  assert_not_same "0 0" "$detail"
}

function test_parallel_summary_records_exclude_output_and_titles() {
  if ! BASHUNIT_PARALLEL_RUN=true bashunit::parallel::_compute_enabled; then
    bashunit::skip "parallel workers are unavailable on this platform"
    return
  fi
  local dir
  dir="$(bashunit::temp_dir)"
  cat >"$dir/worker_test.sh" <<'FIXTURE'
function test_quiet_worker() { assert_same 1 1; }
function test_talkative_worker() {
  bashunit::set_test_title "talkative worker"
  printf '%s' 'hello from the worker'
  assert_same 1 1
}
function tear_down_after_script() {
  cp "$TEMP_DIR_PARALLEL_TEST_SUITE"/*/*.result "$WORKER_RECORDS/"
}
FIXTURE

  local output status=0
  output=$(WORKER_RECORDS="$dir" ./bashunit --skip-env-file --no-color --parallel --report-junit "$dir/report.xml" \
    "$dir/worker_test.sh") || status=$?

  assert_same 0 "$status"
  assert_contains '2 passed, 2 total' "$output"
  assert_files_equals "$dir/1.result" "$dir/2.result"
  assert_file_contains "$dir/report.xml" 'talkative worker'
  assert_file_contains "$dir/report.xml" '<system-out>hello from the worker</system-out>'
}

# Runs three files whose tests end in another order than they are written, with a hook
# that fails, and prints the names of the tests as the reports have them.
function _order_of_reports() { # $@ = options
  local dir=$ORDER_DIR
  ./bashunit "$@" --skip-env-file --simple --report-json "$dir/out.json" --log-junit "$dir/out.xml" \
    --report-html "$dir/out.html" --report-tap "$dir/out.tap" "$dir/tests" >/dev/null 2>&1 || true
  {
    grep -o '"name": "[^"]*"' "$dir/out.json"
    grep -o '<testcase classname="[^"]*" name="[^"]*"' "$dir/out.xml"
    grep -o '<h2>File: .*</h2>\|<td>[A-Z][^<]*</td>' "$dir/out.html"
    grep '^ok\|^not ok' "$dir/out.tap"
  } | sed -e "s|$dir/||g" -e 's/, [0-9.]*m\{0,1\}s//'
}

function test_reports_of_a_parallel_run_have_the_order_of_a_sequential_one() {
  local ORDER_DIR file i
  ORDER_DIR="$(bashunit::temp_dir)"
  mkdir "$ORDER_DIR/tests"
  for file in a b c; do
    for i in 1 2 3 4 5; do
      echo "function test_${file}_$i() { sleep 0.0$((10 - 2 * i)); assert_same 1 1; }"
    done >"$ORDER_DIR/tests/${file}_test.sh"
  done
  echo 'function tear_down_after_script() { return 1; }' >>"$ORDER_DIR/tests/b_test.sh"

  assert_same "$(_order_of_reports --no-parallel)" "$(_order_of_reports --parallel --jobs 4)"
  assert_same 3 "$(($(grep -c '<h2>File:' "$ORDER_DIR/out.html")))"
}

function test_reports_of_a_parallel_run_need_no_sort() {
  local dir
  dir="$(bashunit::temp_dir)"
  printf '#!/bin/sh\nexit 1\n' >"$dir/sort" && chmod +x "$dir/sort"
  printf '%s\n' "function set_up_before_script() { PATH=\"$dir:\$PATH\"; }" \
    'function test_one() { assert_same 1 1; }' 'function test_two() { assert_same 1 1; }' >"$dir/a_test.sh"

  ./bashunit --parallel --skip-env-file --simple --report-json "$dir/out.json" "$dir/a_test.sh" >/dev/null 2>&1

  assert_file_contains "$dir/out.json" '"total": 2, "passed": 2'
}
