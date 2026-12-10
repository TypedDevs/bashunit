#!/usr/bin/env bash

# shellcheck disable=SC2155

# --- load_config_file parser -------------------------------------------------
# Each test runs the parser in a subshell so exported keys never leak into the
# suite's environment.

function test_load_config_file_ignores_comments_and_blank_lines() {
  local rc
  rc="$(bashunit::temp_file "rc")"
  {
    echo "# a comment"
    echo ""
    echo "   # indented comment"
    echo "BU_TEST_RC_PLAIN=value1"
  } >"$rc"

  local out
  out=$(
    unset BU_TEST_RC_PLAIN
    bashunit::env::load_config_file "$rc"
    echo "${BU_TEST_RC_PLAIN:-unset}"
  )

  assert_same "value1" "$out"
}

function test_load_config_file_keeps_suite_options_out_of_parent_and_child_environments() {
  local rc
  rc="$(bashunit::temp_file "rc")"
  cat >"$rc" <<'RC'
[suite:unit]
paths=tests
parallel=true
jobs=4
[suite:acceptance]
retry=2
RC

  local out
  out=$(
    unset paths parallel jobs retry
    bashunit::env::load_config_file "$rc"
    printf '%s|%s|%s|%s\n' "${paths+x}" "${parallel+x}" "${jobs+x}" "${retry+x}"
    bash -c 'printf "%s|%s|%s|%s\n" "${paths+x}" "${parallel+x}" "${jobs+x}" "${retry+x}"'
  )

  assert_same $'|||\n|||' "$out"
}

function test_load_config_file_resumes_global_settings_after_other_section_headers() {
  local rc
  rc="$(bashunit::temp_file "rc")"
  printf '%s\n' 'header=global-header' 'in_suite=true' 'BU_TEST_RC_BEFORE=before' \
    '  [suite:unit]   ' 'paths=tests' '  [global]   ' \
    'export BU_TEST_RC_AFTER="after section"' 'BU_TEST_RC_SPACES=  spaced  ' \
    'BU_TEST_SECTION_PRECEDENCE=from-file' >"$rc"

  local out
  out=$(
    unset BU_TEST_RC_BEFORE BU_TEST_RC_AFTER BU_TEST_RC_SPACES paths header in_suite
    export BU_TEST_SECTION_PRECEDENCE=from-env
    bashunit::env::load_config_file "$rc"
    printf '%s|%s|%s|%s|%s|%s|%s' "${BU_TEST_RC_BEFORE:-}" "${BU_TEST_RC_AFTER:-}" \
      "${BU_TEST_RC_SPACES:-}" "$BU_TEST_SECTION_PRECEDENCE" "${paths+x}" "${header:-}" "${in_suite:-}"
  )

  assert_same 'before|after section|  spaced  |from-env||global-header|true' "$out"
}

function test_load_config_file_strips_export_prefix_and_quotes() {
  local rc
  rc="$(bashunit::temp_file "rc")"
  {
    echo 'export BU_TEST_RC_EXPORTED="double quoted"'
    echo "BU_TEST_RC_SINGLE='single quoted'"
  } >"$rc"

  local out
  out=$(
    unset BU_TEST_RC_EXPORTED BU_TEST_RC_SINGLE
    bashunit::env::load_config_file "$rc"
    echo "${BU_TEST_RC_EXPORTED:-unset}|${BU_TEST_RC_SINGLE:-unset}"
  )

  assert_same "double quoted|single quoted" "$out"
}

function test_load_config_file_existing_environment_wins() {
  local rc
  rc="$(bashunit::temp_file "rc")"
  echo "BU_TEST_RC_PRECEDENCE=from-file" >"$rc"

  local out
  out=$(
    export BU_TEST_RC_PRECEDENCE="from-env"
    bashunit::env::load_config_file "$rc"
    echo "$BU_TEST_RC_PRECEDENCE"
  )

  assert_same "from-env" "$out"
}

function test_load_config_file_skips_invalid_identifiers() {
  local rc
  rc="$(bashunit::temp_file "rc")"
  {
    echo "BU-DASHED=nope"
    echo "1LEADING_DIGIT=nope"
    echo "not a kv line"
    echo "BU_TEST_RC_VALID=yes"
  } >"$rc"

  local out
  out=$(
    unset BU_TEST_RC_VALID
    bashunit::env::load_config_file "$rc"
    echo "${BU_TEST_RC_VALID:-unset}"
  )

  assert_same "yes" "$out"
}

function test_load_config_file_does_not_execute_values() {
  # The parser evals an export line; a command substitution in the value must
  # be stored as literal text, never executed. The identifier guard must also
  # reject keys carrying shell metacharacters.
  local rc marker
  rc="$(bashunit::temp_file "rc")"
  marker="$(bashunit::temp_dir)/rc_injection_marker"
  {
    echo "BU_TEST_RC_CMDSUB=\$(touch $marker)"
    echo "BU_TEST_RC_EVIL; touch $marker=x"
  } >"$rc"

  local out
  out=$(
    unset BU_TEST_RC_CMDSUB
    bashunit::env::load_config_file "$rc"
    echo "${BU_TEST_RC_CMDSUB:-unset}"
  )

  assert_same "\$(touch $marker)" "$out"
  assert_file_not_exists "$marker"
}

function test_load_config_file_missing_file_is_a_noop() {
  local out
  out=$(
    bashunit::env::load_config_file "/nonexistent/.bashunitrc"
    echo "ok $?"
  )

  assert_same "ok 0" "$out"
}
