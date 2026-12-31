#!/usr/bin/env bash
# shellcheck disable=SC2317,SC2034 # The module reads these variables

function set_up() {
  isolate_coverage_state
}

function tear_down() {
  restore_coverage_state
}

function test_coverage_get_hit_lines_returns_zero_when_no_data() {
  _BASHUNIT_COVERAGE_DATA_FILE=""

  local result
  result=$(bashunit::coverage::get_hit_lines "/path/to/file.sh")

  assert_equals "0" "$result"
}

function test_coverage_compute_file_coverage_returns_executable_and_hit_counts() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init

  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
echo "line 1"
echo "line 2"
echo "line 3"
EOF

  {
    echo "${temp_file}:2"
    echo "${temp_file}:3"
  } >>"$_BASHUNIT_COVERAGE_DATA_FILE"

  local result
  result=$(bashunit::coverage::compute_file_coverage "$temp_file")

  assert_equals "3:2" "$result"

  rm -f "$temp_file"
}

function test_coverage_compute_file_coverage_zero_hits() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init

  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
echo "line 1"
echo "line 2"
EOF

  local result
  result=$(bashunit::coverage::compute_file_coverage "$temp_file")

  assert_equals "2:0" "$result"

  rm -f "$temp_file"
}

function test_coverage_compute_file_coverage_ignores_non_executable_hits() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init

  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
# comment
echo "line 3"
EOF

  {
    echo "${temp_file}:1"
    echo "${temp_file}:2"
    echo "${temp_file}:3"
  } >>"$_BASHUNIT_COVERAGE_DATA_FILE"

  local result
  result=$(bashunit::coverage::compute_file_coverage "$temp_file")

  assert_equals "1:1" "$result"

  rm -f "$temp_file"
}

# === Line hits tests ===

function test_coverage_get_all_line_hits_counts_per_line() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init

  local test_file
  test_file="$(bashunit::temp_file coverage_line_hits).sh"
  printf 'echo one\necho two\necho three\necho four\necho five\n' >"$test_file"
  {
    echo "${test_file}:5"
    echo "${test_file}:5"
    echo "${test_file}:5"
  } >>"$_BASHUNIT_COVERAGE_DATA_FILE"

  local result
  result=$(bashunit::coverage::get_all_line_hits "$test_file")

  rm -f "$test_file"

  assert_equals "5:3" "$result"
}

function test_an_error_of_the_aggregation_is_shown() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init
  # One name in the file system, and longer than one can be.
  local path
  path="/$(printf 'folder/%.0s' {1..60})file.sh"
  echo "$path:1" >"$_BASHUNIT_COVERAGE_DATA_FILE"
  bashunit::coverage::invalidate_hits_aggregation

  assert_not_empty "$(bashunit::coverage::ensure_hits_aggregated 2>&1)"
}
