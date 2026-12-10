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

function test_coverage_report_text_line_hits_lists_covered_lines_with_counts() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init

  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
echo "hot"
echo "cold"
EOF

  echo "$temp_file" >"$_BASHUNIT_COVERAGE_TRACKED_FILES"
  printf '%s:2\n%s:2\n%s:2\n' "$temp_file" "$temp_file" "$temp_file" >>"$_BASHUNIT_COVERAGE_DATA_FILE"

  local output
  output=$(bashunit::coverage::report_text_line_hits)

  assert_contains "Line Hits" "$output"
  # Covered line 2 ran three times.
  assert_contains "2:3" "$output"

  rm -f "$temp_file"
}

function test_coverage_report_text_shows_no_files_message() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init

  # Empty tracked files
  : >"$_BASHUNIT_COVERAGE_TRACKED_FILES"

  local output
  output=$(bashunit::coverage::report_text)

  assert_contains "Total: 0/0 (0%)" "$output"
}

function test_coverage_report_text_includes_function_summary_when_enabled() {
  BASHUNIT_COVERAGE="true"
  export BASHUNIT_COVERAGE_SHOW_FUNCTIONS="true"
  bashunit::coverage::init

  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
function alpha() {
  echo "alpha"
}
function beta() {
  echo "beta"
}
EOF

  echo "$temp_file" >"$_BASHUNIT_COVERAGE_TRACKED_FILES"
  echo "${temp_file}:3" >>"$_BASHUNIT_COVERAGE_DATA_FILE"

  local output
  output=$(bashunit::coverage::report_text)

  assert_contains "alpha" "$output"
  assert_contains "beta" "$output"
  assert_contains "Functions" "$output"

  unset BASHUNIT_COVERAGE_SHOW_FUNCTIONS
  rm -f "$temp_file"
}

function test_coverage_report_text_omits_function_summary_by_default() {
  BASHUNIT_COVERAGE="true"
  unset BASHUNIT_COVERAGE_SHOW_FUNCTIONS
  bashunit::coverage::init

  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
function only_fn() {
  echo "x"
}
EOF

  echo "$temp_file" >"$_BASHUNIT_COVERAGE_TRACKED_FILES"

  local output
  output=$(bashunit::coverage::report_text)

  assert_not_contains "only_fn" "$output"

  rm -f "$temp_file"
}

function test_coverage_report_text_lists_uncovered_hotspots_when_enabled() {
  BASHUNIT_COVERAGE="true"
  export BASHUNIT_COVERAGE_SHOW_UNCOVERED="true"
  bashunit::coverage::init

  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
echo "covered"
echo "uncovered-1"
echo "uncovered-2"
EOF

  echo "$temp_file" >"$_BASHUNIT_COVERAGE_TRACKED_FILES"
  echo "${temp_file}:2" >>"$_BASHUNIT_COVERAGE_DATA_FILE"

  local output
  output=$(bashunit::coverage::report_text)

  assert_contains "Uncovered" "$output"
  # Lines 3 and 4 are uncovered, rendered as a compressed range "3-4"
  assert_contains "3-4" "$output"

  unset BASHUNIT_COVERAGE_SHOW_UNCOVERED
  rm -f "$temp_file"
}

function test_coverage_report_text_uncovered_renders_singletons_separately() {
  BASHUNIT_COVERAGE="true"
  export BASHUNIT_COVERAGE_SHOW_UNCOVERED="true"
  bashunit::coverage::init

  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
echo "uncovered-2"
echo "covered-3"
echo "uncovered-4"
EOF

  echo "$temp_file" >"$_BASHUNIT_COVERAGE_TRACKED_FILES"
  echo "${temp_file}:3" >>"$_BASHUNIT_COVERAGE_DATA_FILE"

  local output
  output=$(bashunit::coverage::report_text)

  # Non-consecutive uncovered lines stay as individual entries
  assert_contains "2,4" "$output"

  unset BASHUNIT_COVERAGE_SHOW_UNCOVERED
  rm -f "$temp_file"
}

function test_coverage_report_text_omits_uncovered_section_by_default() {
  BASHUNIT_COVERAGE="true"
  unset BASHUNIT_COVERAGE_SHOW_UNCOVERED
  bashunit::coverage::init

  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
echo "uncovered"
EOF

  echo "$temp_file" >"$_BASHUNIT_COVERAGE_TRACKED_FILES"

  local output
  output=$(bashunit::coverage::report_text)

  assert_not_contains "Uncovered" "$output"

  rm -f "$temp_file"
}

function test_coverage_report_text_skips_uncovered_section_when_no_misses() {
  BASHUNIT_COVERAGE="true"
  export BASHUNIT_COVERAGE_SHOW_UNCOVERED="true"
  bashunit::coverage::init

  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
echo "covered"
EOF

  echo "$temp_file" >"$_BASHUNIT_COVERAGE_TRACKED_FILES"
  echo "${temp_file}:2" >>"$_BASHUNIT_COVERAGE_DATA_FILE"

  local output
  output=$(bashunit::coverage::report_text)

  assert_not_contains "Uncovered" "$output"

  unset BASHUNIT_COVERAGE_SHOW_UNCOVERED
  rm -f "$temp_file"
}
