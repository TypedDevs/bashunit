#!/usr/bin/env bash
# shellcheck disable=SC2317

# Save original coverage state to restore after tests
_ORIG_COVERAGE_DATA_FILE=""
_ORIG_COVERAGE_TRACKED_FILES=""
_ORIG_COVERAGE_TRACKED_CACHE_FILE=""
_ORIG_COVERAGE=""
_ORIG_COVERAGE_PATHS=""
_ORIG_COVERAGE_EXCLUDE=""
_ORIG_COVERAGE_REPORT=""
_ORIG_COVERAGE_MIN=""

function set_up() {
  # Save original coverage state
  _ORIG_COVERAGE_DATA_FILE="$_BASHUNIT_COVERAGE_DATA_FILE"
  _ORIG_COVERAGE_TRACKED_FILES="$_BASHUNIT_COVERAGE_TRACKED_FILES"
  _ORIG_COVERAGE_TRACKED_CACHE_FILE="$_BASHUNIT_COVERAGE_TRACKED_CACHE_FILE"
  _ORIG_COVERAGE="${BASHUNIT_COVERAGE:-}"
  _ORIG_COVERAGE_PATHS="${BASHUNIT_COVERAGE_PATHS:-}"
  _ORIG_COVERAGE_EXCLUDE="${BASHUNIT_COVERAGE_EXCLUDE:-}"
  _ORIG_COVERAGE_REPORT="${BASHUNIT_COVERAGE_REPORT:-}"
  _ORIG_COVERAGE_MIN="${BASHUNIT_COVERAGE_MIN:-}"

  # Reset coverage state for testing
  _BASHUNIT_COVERAGE_DATA_FILE=""
  _BASHUNIT_COVERAGE_TRACKED_FILES=""
  _BASHUNIT_COVERAGE_TRACKED_CACHE_FILE=""
  export BASHUNIT_COVERAGE="false"
  export BASHUNIT_COVERAGE_PATHS="src/"
  export BASHUNIT_COVERAGE_EXCLUDE="tests/*,vendor/*,*_test.sh,*Test.sh"
  export BASHUNIT_COVERAGE_REPORT=""
  export BASHUNIT_COVERAGE_MIN=""
}

function tear_down() {
  # Clean up any coverage temp files created by tests
  if [ -n "$_BASHUNIT_COVERAGE_DATA_FILE" ] &&
    [ "$_BASHUNIT_COVERAGE_DATA_FILE" != "$_ORIG_COVERAGE_DATA_FILE" ]; then
    local coverage_dir
    coverage_dir=$(dirname "$_BASHUNIT_COVERAGE_DATA_FILE")
    rm -rf "$coverage_dir" 2>/dev/null || true
  fi

  # Restore original coverage state
  _BASHUNIT_COVERAGE_DATA_FILE="$_ORIG_COVERAGE_DATA_FILE"
  _BASHUNIT_COVERAGE_TRACKED_FILES="$_ORIG_COVERAGE_TRACKED_FILES"
  _BASHUNIT_COVERAGE_TRACKED_CACHE_FILE="$_ORIG_COVERAGE_TRACKED_CACHE_FILE"
  if [ -n "$_ORIG_COVERAGE" ]; then
    export BASHUNIT_COVERAGE="$_ORIG_COVERAGE"
  else
    unset BASHUNIT_COVERAGE
  fi
  if [ -n "$_ORIG_COVERAGE_PATHS" ]; then
    export BASHUNIT_COVERAGE_PATHS="$_ORIG_COVERAGE_PATHS"
  else
    unset BASHUNIT_COVERAGE_PATHS
  fi
  if [ -n "$_ORIG_COVERAGE_EXCLUDE" ]; then
    export BASHUNIT_COVERAGE_EXCLUDE="$_ORIG_COVERAGE_EXCLUDE"
  else
    unset BASHUNIT_COVERAGE_EXCLUDE
  fi
  if [ -n "$_ORIG_COVERAGE_REPORT" ]; then
    export BASHUNIT_COVERAGE_REPORT="$_ORIG_COVERAGE_REPORT"
  else
    unset BASHUNIT_COVERAGE_REPORT
  fi
  if [ -n "$_ORIG_COVERAGE_MIN" ]; then
    export BASHUNIT_COVERAGE_MIN="$_ORIG_COVERAGE_MIN"
  else
    unset BASHUNIT_COVERAGE_MIN
  fi
}

function test_coverage_html_renders_test_attribution_tooltip() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init

  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
echo "covered line"
EOF

  echo "${temp_file}:2" >>"$_BASHUNIT_COVERAGE_DATA_FILE"
  echo "${temp_file}:2|tests/unit/sample_test.sh:test_should_do_thing" \
    >>"$_BASHUNIT_COVERAGE_TEST_HITS_FILE"

  local out_html
  out_html=$(mktemp)
  bashunit::coverage::generate_file_html "$temp_file" "$out_html"

  local content
  content=$(cat "$out_html")

  assert_contains 'class="hits-tooltip"' "$content"
  assert_contains "Tests hitting this line" "$content"
  assert_contains "sample_test.sh" "$content"
  assert_contains "test_should_do_thing" "$content"
  assert_contains 'class="hits-badge has-tooltip"' "$content"

  rm -f "$temp_file" "$out_html"
}

function test_coverage_html_tooltip_dedupes_repeated_test_hits() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init

  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
echo "covered"
EOF

  echo "${temp_file}:2" >>"$_BASHUNIT_COVERAGE_DATA_FILE"
  # Same test recorded multiple times (typical for loops)
  {
    echo "${temp_file}:2|tests/unit/dup_test.sh:test_one"
    echo "${temp_file}:2|tests/unit/dup_test.sh:test_one"
    echo "${temp_file}:2|tests/unit/dup_test.sh:test_one"
  } >>"$_BASHUNIT_COVERAGE_TEST_HITS_FILE"

  local out_html
  out_html=$(mktemp)
  bashunit::coverage::generate_file_html "$temp_file" "$out_html"

  local count
  count=$(grep -c "test_one</span>" "$out_html" || true)

  # Tooltip should list test_one exactly once despite multiple records
  assert_equals "1" "$count"

  rm -f "$temp_file" "$out_html"
}

function test_coverage_html_omits_tooltip_when_no_test_data() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init

  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
echo "no tests recorded"
EOF

  echo "${temp_file}:2" >>"$_BASHUNIT_COVERAGE_DATA_FILE"

  local out_html
  out_html=$(mktemp)
  bashunit::coverage::generate_file_html "$temp_file" "$out_html"

  local content
  content=$(cat "$out_html")

  assert_not_contains "Tests hitting this line" "$content"
  assert_not_contains 'class="hits-badge has-tooltip"' "$content"

  rm -f "$temp_file" "$out_html"
}

function test_coverage_html_file_page_marks_covered_and_uncovered_rows() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init

  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
echo "covered"
echo "uncovered"
EOF

  echo "${temp_file}:2" >>"$_BASHUNIT_COVERAGE_DATA_FILE"

  local out_html
  out_html=$(mktemp)
  bashunit::coverage::generate_file_html "$temp_file" "$out_html"

  local content
  content=$(cat "$out_html")

  assert_contains 'class="covered line-anchor"' "$content"
  assert_contains 'class="uncovered line-anchor"' "$content"
  # Line 1 (shebang) is non-executable -> no covered/uncovered class
  assert_contains 'id="line-1" class=" line-anchor"' "$content"

  rm -f "$temp_file" "$out_html"
}

function test_coverage_html_file_page_escapes_special_chars() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init

  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
echo "<tag> & 'quote'"
EOF

  local out_html
  out_html=$(mktemp)
  bashunit::coverage::generate_file_html "$temp_file" "$out_html"

  local content
  content=$(cat "$out_html")

  assert_contains "&lt;tag&gt;" "$content"
  assert_contains "&amp;" "$content"
  # Raw <tag> must not appear in the code cell content
  assert_not_contains '<td class="code">echo "<tag>' "$content"

  rm -f "$temp_file" "$out_html"
}
