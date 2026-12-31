#!/usr/bin/env bash
# shellcheck disable=SC2317,SC2034 # The module reads these variables

function set_up() {
  isolate_coverage_state
}

function tear_down() {
  restore_coverage_state
}

function test_coverage_disabled_by_default() {
  assert_equals "false" "$BASHUNIT_COVERAGE"
}

function test_is_coverage_enabled_returns_false_when_disabled() {
  BASHUNIT_COVERAGE="false"
  local result
  result=$(bashunit::env::is_coverage_enabled && echo "true" || echo "false")
  assert_equals "false" "$result"
}

function test_is_coverage_enabled_returns_true_when_enabled() {
  BASHUNIT_COVERAGE="true"
  local result
  result=$(bashunit::env::is_coverage_enabled && echo "true" || echo "false")
  assert_equals "true" "$result"
}

function test_coverage_init_creates_temp_files() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init

  assert_not_empty "$_BASHUNIT_COVERAGE_DATA_FILE"
  assert_not_empty "$_BASHUNIT_COVERAGE_TRACKED_FILES"
  assert_file_exists "$_BASHUNIT_COVERAGE_DATA_FILE"
  assert_file_exists "$_BASHUNIT_COVERAGE_TRACKED_FILES"
}

function test_coverage_init_does_nothing_when_disabled() {
  BASHUNIT_COVERAGE="false"
  bashunit::coverage::init

  assert_empty "$_BASHUNIT_COVERAGE_DATA_FILE"
}

function test_coverage_should_track_excludes_test_files() {
  BASHUNIT_COVERAGE="true"
  BASHUNIT_COVERAGE_PATHS=""
  BASHUNIT_COVERAGE_EXCLUDE="*_test.sh"
  bashunit::coverage::init

  local result
  result=$(bashunit::coverage::should_track '/path/to/my_test.sh' && echo "tracked" || echo "excluded")
  assert_equals "excluded" "$result"
}

function test_coverage_should_track_excludes_vendor() {
  BASHUNIT_COVERAGE="true"
  BASHUNIT_COVERAGE_PATHS=""
  BASHUNIT_COVERAGE_EXCLUDE="vendor/*"
  bashunit::coverage::init

  local result
  result=$(bashunit::coverage::should_track '/project/vendor/lib.sh' && echo "tracked" || echo "excluded")
  assert_equals "excluded" "$result"
}

function test_coverage_should_track_excludes_bashunit_src() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init

  local result
  result=$(bashunit::coverage::should_track '/path/to/bashunit/src/runner.sh' && echo "tracked" || echo "excluded")
  assert_equals "excluded" "$result"
}

function test_coverage_get_executable_lines_counts_correctly() {
  local temp_file
  temp_file=$(mktemp)

  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash

# This is a comment
function my_func() {
  echo "hello"
  echo "world"
}

my_func
EOF

  # The lines 5, 6 and 9.

  local count
  count=$(bashunit::coverage::get_executable_lines "$temp_file")

  assert_equals "3" "$count"

  rm -f "$temp_file"
}

function test_coverage_get_executable_lines_ignores_case_comments_and_done_redirects() {
  local temp_file
  temp_file=$(mktemp)

  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
function demo() {
  case "$1" in
    *thing) # Looks for thing at end of text
      echo "thing"
      ;;
    *) # fallback branch
      echo "other"
      ;;
  esac

  while read -r line; do
    echo "$line"
  done < /path/to/file

  while read -r item; do
    echo "$item"
  done <<<"$some_var"

  while read -r x; do
    echo "$x"
  done | sort
}
EOF

  # The `case` and the two lines in it, and three loops with one line each.
  local count
  count=$(bashunit::coverage::get_executable_lines "$temp_file")

  assert_equals "9" "$count"

  rm -f "$temp_file"
}

function test_coverage_get_executable_lines_does_not_exit_under_set_e() {
  local temp_file
  temp_file=$(mktemp)

  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
echo "line 1"
echo "line 2"
EOF

  # `((var++))` returns 1 when the variable is 0, which ends a function under set -e.
  local result
  result=$(
    set -e
    bashunit::coverage::get_executable_lines "$temp_file"
  )

  assert_equals "2" "$result"

  rm -f "$temp_file"
}

function test_coverage_record_line_writes_to_file() {
  BASHUNIT_COVERAGE="true"
  BASHUNIT_COVERAGE_PATHS="/"
  BASHUNIT_COVERAGE_EXCLUDE=""
  bashunit::coverage::init

  local test_file="/some/path/script.sh"
  bashunit::coverage::record_line "$test_file" "10"
  bashunit::coverage::record_line "$test_file" "20"
  bashunit::coverage::record_line "$test_file" "10"

  # In parallel mode, data is written to a per-process file
  local data_file="$_BASHUNIT_COVERAGE_DATA_FILE"
  if bashunit::parallel::is_enabled; then
    data_file="${_BASHUNIT_COVERAGE_DATA_FILE}.$$"
  fi

  local content
  content=$(cat "$data_file")

  assert_contains "$test_file:10" "$content"
  assert_contains "$test_file:20" "$content"
}

function test_coverage_records_even_when_printf_is_spied() {
  BASHUNIT_COVERAGE="true"
  BASHUNIT_COVERAGE_PATHS="/"
  BASHUNIT_COVERAGE_EXCLUDE=""
  bashunit::coverage::init

  local test_file="/some/path/script.sh"

  bashunit::spy printf
  bashunit::coverage::record_line "$test_file" "10"
  bashunit::coverage::record_line "$test_file" "20"
  bashunit::unmock printf

  local data_file="$_BASHUNIT_COVERAGE_DATA_FILE"
  if bashunit::parallel::is_enabled; then
    data_file="${_BASHUNIT_COVERAGE_DATA_FILE}.$$"
  fi

  local content
  content=$(cat "$data_file")

  assert_contains "$test_file:10" "$content"
  assert_contains "$test_file:20" "$content"
}

function test_coverage_cleanup_removes_temp_files() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init

  local coverage_dir
  coverage_dir=$(dirname "$_BASHUNIT_COVERAGE_DATA_FILE")

  assert_directory_exists "$coverage_dir"

  bashunit::coverage::cleanup

  assert_directory_not_exists "$coverage_dir"
}

function test_coverage_default_paths_is_empty_for_auto_discovery() {
  assert_equals "" "$_BASHUNIT_DEFAULT_COVERAGE_PATHS"
}

function test_coverage_should_track_caches_decisions() {
  BASHUNIT_COVERAGE="true"
  BASHUNIT_COVERAGE_PATHS="/"
  BASHUNIT_COVERAGE_EXCLUDE=""
  bashunit::coverage::init

  local test_file="/some/path/script.sh"

  bashunit::coverage::should_track "$test_file"

  # A parallel run has a cache for each process.
  local cache_file="$_BASHUNIT_COVERAGE_TRACKED_CACHE_FILE"
  if bashunit::parallel::is_enabled; then
    cache_file="${cache_file}.$$"
  fi

  local cache_content
  cache_content=$(cat "$cache_file")

  assert_contains "${test_file}:" "$cache_content"
}
