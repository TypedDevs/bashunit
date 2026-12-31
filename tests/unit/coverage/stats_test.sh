#!/usr/bin/env bash
# shellcheck disable=SC2317,SC2034 # The module reads these variables

function set_up() {
  isolate_coverage_state
}

function tear_down() {
  restore_coverage_state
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

function test_coverage_cached_stats_to_slots_computes_a_file_that_is_not_cached() {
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

  bashunit::coverage::cached_stats_to_slots "$temp_file"

  assert_same "2" "$_BASHUNIT_COVERAGE_FILE_STATS_EXEC_OUT"
  assert_same "0" "$_BASHUNIT_COVERAGE_FILE_STATS_HIT_OUT"
  assert_same "0" "$_BASHUNIT_COVERAGE_FILE_STATS_PCT_OUT"
  assert_same "low" "$_BASHUNIT_COVERAGE_FILE_STATS_CLASS_OUT"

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
  assert_equals "2" "${_BASHUNIT_COVERAGE_STATS_EXEC[0]}"

  rm -f "$temp_file"
}

# === Coverage class tests ===

function test_coverage_class_returns_high() {
  export BASHUNIT_COVERAGE_THRESHOLD_HIGH=80
  export BASHUNIT_COVERAGE_THRESHOLD_LOW=50
  bashunit::coverage::class_to_slot 85
  assert_equals "high" "$_BASHUNIT_COVERAGE_CLASS_OUT"
}

function test_coverage_class_returns_medium() {
  export BASHUNIT_COVERAGE_THRESHOLD_HIGH=80
  export BASHUNIT_COVERAGE_THRESHOLD_LOW=50
  bashunit::coverage::class_to_slot 65
  assert_equals "medium" "$_BASHUNIT_COVERAGE_CLASS_OUT"
}

function test_coverage_class_returns_low() {
  export BASHUNIT_COVERAGE_THRESHOLD_HIGH=80
  export BASHUNIT_COVERAGE_THRESHOLD_LOW=50
  bashunit::coverage::class_to_slot 30
  assert_equals "low" "$_BASHUNIT_COVERAGE_CLASS_OUT"
}

function test_coverage_class_boundary_high() {
  export BASHUNIT_COVERAGE_THRESHOLD_HIGH=80
  export BASHUNIT_COVERAGE_THRESHOLD_LOW=50
  bashunit::coverage::class_to_slot 80
  assert_equals "high" "$_BASHUNIT_COVERAGE_CLASS_OUT"
}

function test_coverage_class_boundary_low() {
  export BASHUNIT_COVERAGE_THRESHOLD_HIGH=80
  export BASHUNIT_COVERAGE_THRESHOLD_LOW=50
  bashunit::coverage::class_to_slot 50
  assert_equals "medium" "$_BASHUNIT_COVERAGE_CLASS_OUT"
}

# _BASHUNIT_DEFAULT_COVERAGE_THRESHOLD_HIGH/_LOW (env.sh) are the single source
# of truth for the threshold defaults. When the BASHUNIT_COVERAGE_THRESHOLD_*
# env vars are unset, class_to_slot must fall back to those same globals
# rather than an independently hardcoded number, so the two never drift apart.
function test_coverage_class_falls_back_to_the_default_high_threshold_when_unset() {
  unset BASHUNIT_COVERAGE_THRESHOLD_HIGH
  unset BASHUNIT_COVERAGE_THRESHOLD_LOW
  bashunit::coverage::class_to_slot "$_BASHUNIT_DEFAULT_COVERAGE_THRESHOLD_HIGH"
  assert_equals "high" "$_BASHUNIT_COVERAGE_CLASS_OUT"
}

function test_coverage_class_falls_back_to_the_default_low_threshold_when_unset() {
  unset BASHUNIT_COVERAGE_THRESHOLD_HIGH
  unset BASHUNIT_COVERAGE_THRESHOLD_LOW
  bashunit::coverage::class_to_slot "$_BASHUNIT_DEFAULT_COVERAGE_THRESHOLD_LOW"
  assert_equals "medium" "$_BASHUNIT_COVERAGE_CLASS_OUT"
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
