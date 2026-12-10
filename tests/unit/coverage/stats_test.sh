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

function test_coverage_check_threshold_passes_when_no_minimum() {
  BASHUNIT_COVERAGE="true"
  BASHUNIT_COVERAGE_MIN=""
  bashunit::coverage::init

  assert_successful_code "bashunit::coverage::check_threshold"
}

function test_coverage_check_threshold_fails_when_below_minimum() {
  BASHUNIT_COVERAGE="true"
  BASHUNIT_COVERAGE_MIN="80"
  bashunit::coverage::init

  # Create a tracked file with some executable lines but no hits
  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
echo "line 1"
echo "line 2"
EOF

  echo "$temp_file" >"$_BASHUNIT_COVERAGE_TRACKED_FILES"

  # Capture only the exit code, suppress output
  local result
  if bashunit::coverage::check_threshold >/dev/null 2>&1; then
    result="passed"
  else
    result="failed"
  fi

  assert_equals "failed" "$result"

  rm -f "$temp_file"
}

function test_coverage_get_file_stats_returns_formatted_string() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init

  # Create a test file with known content
  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
echo "line 1"
echo "line 2"
EOF

  # No hits recorded, so 0% coverage
  local result
  result=$(bashunit::coverage::get_file_stats "$temp_file")

  # Format: executable:hit:pct:class
  assert_matches "^2:0:0:low$" "$result"

  rm -f "$temp_file"
}

# BASHUNIT_COVERAGE_PATHS stays empty across precompute: it seeds the tracked
# list from that variable now (#1053), and this asserts on exactly the one file
# the test wrote. The test subshell dies with the value, so nothing restores it.
function test_coverage_precompute_file_stats_populates_cache() {
  BASHUNIT_COVERAGE="true"
  BASHUNIT_COVERAGE_PATHS=""
  bashunit::coverage::init

  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
echo "line 1"
echo "line 2"
EOF

  echo "$temp_file" >"$_BASHUNIT_COVERAGE_TRACKED_FILES"

  bashunit::coverage::precompute_file_stats

  assert_equals "1" "$_BASHUNIT_COVERAGE_STATS_COUNT"
  assert_equals "$temp_file" "${_BASHUNIT_COVERAGE_STATS_FILES[0]}"
  assert_equals "2" "${_BASHUNIT_COVERAGE_STATS_EXEC[0]}"

  rm -f "$temp_file"
}

function test_coverage_get_cached_stats_returns_same_as_get_file_stats() {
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

  bashunit::coverage::precompute_file_stats

  local cached direct
  cached=$(bashunit::coverage::get_cached_stats "$temp_file")
  direct=$(bashunit::coverage::get_file_stats "$temp_file")

  assert_equals "$direct" "$cached"

  rm -f "$temp_file"
}

function test_coverage_get_cached_stats_falls_back_when_not_cached() {
  _BASHUNIT_COVERAGE_STATS_COUNT=0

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

  local cached direct
  cached=$(bashunit::coverage::get_cached_stats "$temp_file")
  direct=$(bashunit::coverage::get_file_stats "$temp_file")

  assert_equals "$direct" "$cached"

  rm -f "$temp_file"
}

function test_coverage_split_stats_populates_all_four_slots() {
  bashunit::coverage::split_stats "12:8:66:medium"

  assert_equals "12" "$_BASHUNIT_COVERAGE_SPLIT_EXEC_OUT"
  assert_equals "8" "$_BASHUNIT_COVERAGE_SPLIT_HIT_OUT"
  assert_equals "66" "$_BASHUNIT_COVERAGE_SPLIT_PCT_OUT"
  assert_equals "medium" "$_BASHUNIT_COVERAGE_SPLIT_CLASS_OUT"
}

function test_coverage_split_stats_round_trips_get_cached_stats() {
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
  bashunit::coverage::precompute_file_stats

  local stats
  stats=$(bashunit::coverage::get_cached_stats "$temp_file")
  bashunit::coverage::split_stats "$stats"

  assert_equals "2" "$_BASHUNIT_COVERAGE_SPLIT_EXEC_OUT"
  local rebuilt="${_BASHUNIT_COVERAGE_SPLIT_EXEC_OUT}:${_BASHUNIT_COVERAGE_SPLIT_HIT_OUT}"
  rebuilt="${rebuilt}:${_BASHUNIT_COVERAGE_SPLIT_PCT_OUT}:${_BASHUNIT_COVERAGE_SPLIT_CLASS_OUT}"
  assert_equals "$stats" "$rebuilt"

  rm -f "$temp_file"
}

# === Coverage class tests ===

function test_coverage_get_coverage_class_returns_high() {
  local result
  export BASHUNIT_COVERAGE_THRESHOLD_HIGH=80
  export BASHUNIT_COVERAGE_THRESHOLD_LOW=50
  result=$(bashunit::coverage::get_coverage_class 85)
  assert_equals "high" "$result"
}

function test_coverage_get_coverage_class_returns_medium() {
  local result
  export BASHUNIT_COVERAGE_THRESHOLD_HIGH=80
  export BASHUNIT_COVERAGE_THRESHOLD_LOW=50
  result=$(bashunit::coverage::get_coverage_class 65)
  assert_equals "medium" "$result"
}

function test_coverage_get_coverage_class_returns_low() {
  local result
  export BASHUNIT_COVERAGE_THRESHOLD_HIGH=80
  export BASHUNIT_COVERAGE_THRESHOLD_LOW=50
  result=$(bashunit::coverage::get_coverage_class 30)
  assert_equals "low" "$result"
}

function test_coverage_get_coverage_class_boundary_high() {
  local result
  export BASHUNIT_COVERAGE_THRESHOLD_HIGH=80
  export BASHUNIT_COVERAGE_THRESHOLD_LOW=50
  result=$(bashunit::coverage::get_coverage_class 80)
  assert_equals "high" "$result"
}

function test_coverage_get_coverage_class_boundary_low() {
  local result
  export BASHUNIT_COVERAGE_THRESHOLD_HIGH=80
  export BASHUNIT_COVERAGE_THRESHOLD_LOW=50
  result=$(bashunit::coverage::get_coverage_class 50)
  assert_equals "medium" "$result"
}

# _BASHUNIT_DEFAULT_COVERAGE_THRESHOLD_HIGH/_LOW (env.sh) are the single source
# of truth for the threshold defaults. When the BASHUNIT_COVERAGE_THRESHOLD_*
# env vars are unset, get_coverage_class must fall back to those same globals
# rather than an independently hardcoded number, so the two never drift apart.
function test_coverage_get_coverage_class_falls_back_to_the_default_high_threshold_when_unset() {
  local result
  unset BASHUNIT_COVERAGE_THRESHOLD_HIGH
  unset BASHUNIT_COVERAGE_THRESHOLD_LOW
  result=$(bashunit::coverage::get_coverage_class "$_BASHUNIT_DEFAULT_COVERAGE_THRESHOLD_HIGH")
  assert_equals "high" "$result"
}

function test_coverage_get_coverage_class_falls_back_to_the_default_low_threshold_when_unset() {
  local result
  unset BASHUNIT_COVERAGE_THRESHOLD_HIGH
  unset BASHUNIT_COVERAGE_THRESHOLD_LOW
  result=$(bashunit::coverage::get_coverage_class "$_BASHUNIT_DEFAULT_COVERAGE_THRESHOLD_LOW")
  assert_equals "medium" "$result"
}

# === Percentage calculation tests ===

function test_coverage_calculate_percentage_basic() {
  local result
  result=$(bashunit::coverage::calculate_percentage 5 10)
  assert_equals "50" "$result"
}

function test_coverage_calculate_percentage_full_coverage() {
  local result
  result=$(bashunit::coverage::calculate_percentage 100 100)
  assert_equals "100" "$result"
}

function test_coverage_calculate_percentage_zero_hits() {
  local result
  result=$(bashunit::coverage::calculate_percentage 0 50)
  assert_equals "0" "$result"
}

function test_coverage_calculate_percentage_zero_executable() {
  local result
  result=$(bashunit::coverage::calculate_percentage 0 0)
  assert_equals "0" "$result"
}
