#!/usr/bin/env bash
set -euo pipefail

# A title is a text of the user. It can have characters of HTML, also a <script>, and a "|",
# which separates the fields of a row.

function set_up_before_script() {
  BASHUNIT_BIN="$(pwd)/bashunit"
}

function set_up() {
  WORKDIR="$(bashunit::temp_dir)"
}

function _report_with_title() { # $1 = title
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' 'function test_titled() {'
    printf '  bashunit::set_test_title "%s"\n' "$1"
    printf '%s\n' '  assert_same 1 1'
    printf '%s\n' '}'
  } >"$WORKDIR/t_test.sh"

  (cd "$WORKDIR" && "$BASHUNIT_BIN" --no-parallel --report-html rep.html t_test.sh >/dev/null 2>&1) || true
  cat "$WORKDIR/rep.html"
}

function test_a_title_with_markup_is_escaped() {
  local html
  html="$(_report_with_title '<script>alert(1)</script>')"

  assert_not_contains "<script>alert(1)</script>" "$html"
  assert_contains "&lt;script&gt;" "$html"
}

function test_a_title_with_an_ampersand_is_escaped() {
  local html
  html="$(_report_with_title 'a & b')"

  assert_contains "a &amp; b" "$html"
}

function test_a_title_with_a_pipe_keeps_the_columns_aligned() {
  local html
  html="$(_report_with_title 'before|after')"

  assert_contains 'class="passed"' "$html"
  assert_not_contains 'class="after"' "$html"
  assert_contains "<td>passed</td>" "$html"
}

function test_a_title_with_a_pipe_still_reads_as_written() {
  local html
  html="$(_report_with_title 'before|after')"

  assert_contains "<td>before|after</td>" "$html"
}

function test_a_plain_title_is_unchanged() {
  local html
  html="$(_report_with_title 'plain title')"

  assert_contains "<td>plain title</td>" "$html"
  assert_contains 'class="passed"' "$html"
}

function _report_for_failing_test() {
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' 'function test_bad() { assert_same "want" "got"; }'
    printf '%s\n' 'function test_good() { assert_same 1 1; }'
  } >"$WORKDIR/f_test.sh"

  (cd "$WORKDIR" && "$BASHUNIT_BIN" --no-parallel --report-html rep.html f_test.sh >/dev/null 2>&1) || true
  cat "$WORKDIR/rep.html"
}

function test_the_report_explains_why_a_test_failed() {
  local html
  html="$(_report_for_failing_test)"

  assert_contains "Failures" "$html"
  assert_contains "Expected" "$html"
  assert_contains "want" "$html"
  assert_contains "got" "$html"
}

function test_the_failure_names_its_file_and_line() {
  local html
  html="$(_report_for_failing_test)"

  assert_contains "f_test.sh:2" "$html"
}

function test_a_passing_run_has_no_failures_section() {
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' 'function test_good() { assert_same 1 1; }'
  } >"$WORKDIR/g_test.sh"

  local html
  (cd "$WORKDIR" && "$BASHUNIT_BIN" --no-parallel --report-html ok.html g_test.sh >/dev/null 2>&1) || true
  html="$(cat "$WORKDIR/ok.html")"

  assert_not_contains "Failures" "$html"
}

function test_a_failure_message_with_markup_is_escaped() {
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' 'function test_markup() { assert_same "<b>want</b>" "<i>got</i>"; }'
  } >"$WORKDIR/m_test.sh"

  local html
  (cd "$WORKDIR" && "$BASHUNIT_BIN" --no-parallel --report-html m.html m_test.sh >/dev/null 2>&1) || true
  html="$(cat "$WORKDIR/m.html")"

  assert_not_contains "<b>want</b>" "$html"
  assert_contains "&lt;b&gt;want&lt;/b&gt;" "$html"
}

function test_the_summary_counts_a_risky_test() {
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' 'function test_pass() { assert_same 1 1; }'
    printf '%s\n' 'function test_risky() { echo noise; }'
  } >"$WORKDIR/r_test.sh"

  (cd "$WORKDIR" && "$BASHUNIT_BIN" --no-parallel --report-html r.html r_test.sh >/dev/null 2>&1) || true
  local html
  html="$(cat "$WORKDIR/r.html")"

  assert_contains "<th>Risky</th>" "$html"
}

function test_the_summary_reports_flaky() {
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' 'function test_pass() { assert_same 1 1; }'
  } >"$WORKDIR/p_test.sh"

  (cd "$WORKDIR" && "$BASHUNIT_BIN" --no-parallel --report-html p.html p_test.sh >/dev/null 2>&1) || true
  local html
  html="$(cat "$WORKDIR/p.html")"

  assert_contains "<th>Flaky</th>" "$html"
}

# Each test is in one category, so they add up to the total. A flaky test counts as passed, so
# its column is not part of the sum.
function test_the_summary_categories_sum_to_the_total() {
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' 'function test_pass() { assert_same 1 1; }'
    printf '%s\n' 'function test_fail() { assert_same 1 2; }'
    printf '%s\n' 'function test_skip() { bashunit::skip "why" && return; }'
    printf '%s\n' 'function test_todo() { bashunit::todo "later"; }'
    printf '%s\n' 'function test_risky() { echo noise; }'
  } >"$WORKDIR/a_test.sh"

  (cd "$WORKDIR" && "$BASHUNIT_BIN" --no-parallel --report-html a.html a_test.sh >/dev/null 2>&1) || true

  # The summary row is the first <td> run in the document: total, passed,
  # failed, incomplete, skipped, snapshot, risky, flaky, time.
  local -a cells=()
  local cell
  while IFS= read -r cell; do
    cells[${#cells[@]}]="$cell"
  done < <("$GREP" -oE '<td>[0-9]+</td>' "$WORKDIR/a.html" | "$GREP" -oE '[0-9]+' | head -9)

  local total="${cells[0]:-0}"
  local sum=$((${cells[1]:-0} + ${cells[2]:-0} + ${cells[3]:-0} + ${cells[4]:-0} + ${cells[5]:-0} + ${cells[6]:-0}))

  assert_same "$total" "$sum"
}
