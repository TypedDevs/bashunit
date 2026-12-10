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

function test_coverage_report_lcov_generates_valid_format() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init

  # Create a test source file
  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
echo "line 1"
echo "line 2"
EOF

  echo "$temp_file" >"$_BASHUNIT_COVERAGE_TRACKED_FILES"

  # Simulate some hits
  echo "${temp_file}:2" >>"$_BASHUNIT_COVERAGE_DATA_FILE"

  # Generate report to temp file
  local report_file
  report_file=$(mktemp)
  bashunit::coverage::report_lcov "$report_file"

  local content
  content=$(cat "$report_file")

  # Line 1 (shebang) is not counted - only lines 2 and 3 are executable
  assert_contains "TN:" "$content"
  assert_contains "SF:${temp_file}" "$content"
  assert_contains "DA:2," "$content"
  assert_contains "DA:3," "$content"
  assert_contains "LF:2" "$content"
  assert_contains "end_of_record" "$content"

  rm -f "$temp_file" "$report_file"
}

function test_coverage_report_lcov_da_records_carry_execution_counts() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init

  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
echo "hot"
echo "once"
EOF

  echo "$temp_file" >"$_BASHUNIT_COVERAGE_TRACKED_FILES"
  # Line 2 executed three times, line 3 once.
  printf '%s:2\n%s:2\n%s:2\n%s:3\n' \
    "$temp_file" "$temp_file" "$temp_file" "$temp_file" >>"$_BASHUNIT_COVERAGE_DATA_FILE"

  local report_file
  report_file=$(mktemp)
  bashunit::coverage::report_lcov "$report_file"
  local content
  content=$(cat "$report_file")

  # DA counts are the real per-line execution counts, not a boolean.
  assert_contains "DA:2,3" "$content"
  assert_contains "DA:3,1" "$content"

  rm -f "$temp_file" "$report_file"
}

function test_coverage_report_lcov_completes_under_set_e() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init

  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
echo "line 1"
echo "line 2"
EOF

  echo "$temp_file" >"$_BASHUNIT_COVERAGE_TRACKED_FILES"

  local report_file
  report_file=$(mktemp)

  # ((lineno++)) when lineno=0 returns exit code 1 under set -e
  # causing incomplete LCOV output (#618)
  (
    set -e
    bashunit::coverage::report_lcov "$report_file"
  )

  local content
  content=$(cat "$report_file")

  assert_contains "end_of_record" "$content"
  assert_contains "DA:2," "$content"
  assert_contains "DA:3," "$content"

  rm -f "$temp_file" "$report_file"
}

function test_coverage_report_lcov_includes_branch_records_for_if_else() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init

  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
if [ "$1" = "x" ]; then
  echo "taken"
else
  echo "not-taken"
fi
EOF

  echo "$temp_file" >"$_BASHUNIT_COVERAGE_TRACKED_FILES"
  echo "${temp_file}:3" >>"$_BASHUNIT_COVERAGE_DATA_FILE"

  local report_file
  report_file=$(mktemp)
  bashunit::coverage::report_lcov "$report_file"

  local content
  content=$(cat "$report_file")

  assert_contains "BRDA:2,0,0,1" "$content"
  assert_contains "BRDA:2,0,1,0" "$content"
  assert_contains "BRF:2" "$content"
  assert_contains "BRH:1" "$content"

  rm -f "$temp_file" "$report_file"
}

function test_coverage_report_lcov_includes_branch_records_for_case() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init

  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
case "$1" in
a)
  echo "got a"
  ;;
b)
  echo "got b"
  ;;
*)
  echo "other"
  ;;
esac
EOF

  echo "$temp_file" >"$_BASHUNIT_COVERAGE_TRACKED_FILES"
  echo "${temp_file}:7" >>"$_BASHUNIT_COVERAGE_DATA_FILE"

  local report_file
  report_file=$(mktemp)
  bashunit::coverage::report_lcov "$report_file"

  local content
  content=$(cat "$report_file")

  # Three case arms: only the second was hit
  assert_contains "BRDA:2,0,0,0" "$content"
  assert_contains "BRDA:2,0,1,1" "$content"
  assert_contains "BRDA:2,0,2,0" "$content"
  assert_contains "BRF:3" "$content"
  assert_contains "BRH:1" "$content"

  rm -f "$temp_file" "$report_file"
}

function test_coverage_report_lcov_omits_branch_records_when_none_present() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init

  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
echo "no branches"
EOF

  echo "$temp_file" >"$_BASHUNIT_COVERAGE_TRACKED_FILES"

  local report_file
  report_file=$(mktemp)
  bashunit::coverage::report_lcov "$report_file"

  local content
  content=$(cat "$report_file")

  assert_not_contains "BRDA:" "$content"
  assert_contains "BRF:0" "$content"
  assert_contains "BRH:0" "$content"

  rm -f "$temp_file" "$report_file"
}

function test_coverage_report_lcov_includes_function_records() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init

  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
function alpha() {
  echo "in alpha"
}
function beta() {
  echo "in beta"
}
EOF

  echo "$temp_file" >"$_BASHUNIT_COVERAGE_TRACKED_FILES"

  # Hit alpha body (line 3) only; beta body (line 6) not hit
  echo "${temp_file}:3" >>"$_BASHUNIT_COVERAGE_DATA_FILE"

  local report_file
  report_file=$(mktemp)
  bashunit::coverage::report_lcov "$report_file"

  local content
  content=$(cat "$report_file")

  assert_contains "FN:2,alpha" "$content"
  assert_contains "FN:5,beta" "$content"
  assert_contains "FNDA:1,alpha" "$content"
  assert_contains "FNDA:0,beta" "$content"
  assert_contains "FNF:2" "$content"
  assert_contains "FNH:1" "$content"

  rm -f "$temp_file" "$report_file"
}
