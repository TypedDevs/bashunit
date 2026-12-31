#!/usr/bin/env bash
# shellcheck disable=SC2317,SC2034 # The module reads these variables

function set_up() {
  isolate_coverage_state
}

function tear_down() {
  restore_coverage_state
}

function test_coverage_html_index_contains_overall_metrics() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init

  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
echo "a"
echo "b"
echo "c"
EOF

  echo "$temp_file" >"$_BASHUNIT_COVERAGE_TRACKED_FILES"
  {
    echo "${temp_file}:2"
    echo "${temp_file}:3"
  } >>"$_BASHUNIT_COVERAGE_DATA_FILE"

  local out_dir
  out_dir=$(mktemp -d)

  bashunit::coverage::report_html "$out_dir" >/dev/null

  assert_file_exists "$out_dir/index.html"

  local index
  index=$(cat "$out_dir/index.html")

  assert_contains "Code Coverage Report" "$index"
  assert_contains "Overall Code Coverage" "$index"
  # 2 of 3 executable lines hit -> 66%
  assert_contains "66%" "$index"
  assert_contains "$(basename "$temp_file")" "$index"

  rm -rf "$out_dir"
  rm -f "$temp_file"
}

function test_coverage_html_index_creates_per_file_pages() {
  BASHUNIT_COVERAGE="true"
  bashunit::coverage::init

  local temp_file
  temp_file=$(mktemp)
  cat >"$temp_file" <<'EOF'
#!/usr/bin/env bash
echo "covered"
EOF

  echo "$temp_file" >"$_BASHUNIT_COVERAGE_TRACKED_FILES"
  echo "${temp_file}:2" >>"$_BASHUNIT_COVERAGE_DATA_FILE"

  local out_dir
  out_dir=$(mktemp -d)

  bashunit::coverage::report_html "$out_dir" >/dev/null

  # Per-file HTML page exists under files/
  local file_pages
  file_pages=$(find "$out_dir/files/" -maxdepth 1 -type f -name '*.html' | wc -l | tr -d ' ')
  assert_equals "1" "$file_pages"

  rm -rf "$out_dir"
  rm -f "$temp_file"
}
