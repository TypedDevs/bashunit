#!/usr/bin/env bash
# shellcheck disable=SC2317
# shellcheck disable=SC1003 # intentional literal trailing backslashes in test inputs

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

function test_coverage_default_report_is_lcov() {
  assert_equals "coverage/lcov.info" "$_BASHUNIT_DEFAULT_COVERAGE_REPORT"
}

function test_coverage_default_threshold_low_is_50() {
  assert_equals "50" "$_BASHUNIT_DEFAULT_COVERAGE_THRESHOLD_LOW"
}

function test_coverage_default_threshold_high_is_80() {
  assert_equals "80" "$_BASHUNIT_DEFAULT_COVERAGE_THRESHOLD_HIGH"
}

function test_coverage_default_excludes_test_files() {
  assert_contains "*_test.sh" "$_BASHUNIT_DEFAULT_COVERAGE_EXCLUDE"
  assert_contains "*Test.sh" "$_BASHUNIT_DEFAULT_COVERAGE_EXCLUDE"
}

function test_coverage_normalize_path_returns_absolute_path() {
  local temp_file
  temp_file=$(mktemp)

  local result
  result=$(bashunit::coverage::normalize_path "$temp_file")

  # Result should be an absolute path starting with /
  assert_matches "^/" "$result"

  # Result should contain the actual temp file name
  assert_contains "$(basename "$temp_file")" "$result"

  rm -f "$temp_file"
}

function test_coverage_is_executable_line_returns_true_for_commands() {
  local result
  result=$(bashunit::coverage::is_executable_line 'echo "hello"' 2 && echo "yes" || echo "no")
  assert_equals "yes" "$result"
}

function test_coverage_is_executable_line_returns_false_for_comments() {
  local result
  result=$(bashunit::coverage::is_executable_line '# this is a comment' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_shebang() {
  # Shebang is a comment line, not executable (only runs when script invoked directly)
  local result
  result=$(bashunit::coverage::is_executable_line '#!/usr/bin/env bash' 1 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

# Both rule sets, because the reports use one or the other.
function assert_executable() { # $1 = 1 or 0, $2 = line
  local result=0
  bashunit::coverage::is_executable_line "$2" 2 && result=1
  assert_same "$1" "$result"
  assert_same "$1" "$(printf '%s\n' "$2" |
    env LC_ALL=C "$AWK" "$(bashunit::coverage::awk_rules)"'{ print bu_is_executable($0) }')"
}

function provide_declarations() {
  bashunit::data_set 'function my_func() {'
  bashunit::data_set '  my_func() {'
  bashunit::data_set 'my_func ()'
  bashunit::data_set 'function my_func {'
  bashunit::data_set 'function my_func'
  bashunit::data_set 'my_func() { # a comment'
  bashunit::data_set 'my_func() # a comment'
  bashunit::data_set 'function my_func # a comment'
  bashunit::data_set 'my_func() ('
  bashunit::data_set 'deploy-app() {'
  bashunit::data_set 'function build.site {'
  bashunit::data_set 'año_nuevo() {'
  bashunit::data_set 'über() {'
  bashunit::data_set '2fa() {'
}

# @data_provider provide_declarations
function test_coverage_a_declaration_is_not_executable() {
  assert_executable 0 "$1"
}

function provide_statements_like_declarations() {
  bashunit::data_set 'my_func() { echo 1; }'
  bashunit::data_set 'function my_func { echo 1; } # a comment'
  bashunit::data_set 'my_func() (cd /; ls)'
  bashunit::data_set 'my_func() ((x > 0))'
  bashunit::data_set 'list=()'
  bashunit::data_set 'list+=()'
  bashunit::data_set 'local list=()'
  bashunit::data_set 'functions list'
  bashunit::data_set 'deploy-app --now'
  bashunit::data_set 'mkdir {src,lib}'
  bashunit::data_set 'x=$(get)'
  bashunit::data_set 'grep "main()" {'
}

# @data_provider provide_statements_like_declarations
function test_coverage_a_statement_like_a_declaration_is_executable() {
  assert_executable 1 "$1"
}

function test_coverage_is_executable_line_returns_false_for_empty_line() {
  local result
  result=$(bashunit::coverage::is_executable_line '   ' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_brace_only() {
  local result
  result=$(bashunit::coverage::is_executable_line '}' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_then() {
  local result
  result=$(bashunit::coverage::is_executable_line '  then' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_else() {
  local result
  result=$(bashunit::coverage::is_executable_line '  else' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_fi() {
  local result
  result=$(bashunit::coverage::is_executable_line '  fi' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_do() {
  local result
  result=$(bashunit::coverage::is_executable_line '  do' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_done() {
  local result
  result=$(bashunit::coverage::is_executable_line '  done' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_esac() {
  local result
  result=$(bashunit::coverage::is_executable_line '  esac' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_case_terminator() {
  local result
  result=$(bashunit::coverage::is_executable_line '      ;;' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_case_pattern() {
  local result
  result=$(bashunit::coverage::is_executable_line '    --exit)' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_wildcard_case() {
  local result
  result=$(bashunit::coverage::is_executable_line '    *)' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_case_fallthrough() {
  local result
  result=$(bashunit::coverage::is_executable_line '      ;&' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_case_continue() {
  local result
  result=$(bashunit::coverage::is_executable_line '      ;;&' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_in_keyword() {
  local result
  result=$(bashunit::coverage::is_executable_line '  in' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_standalone_paren() {
  local result
  result=$(bashunit::coverage::is_executable_line '  )' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_case_pattern_with_comment() {
  local input='    *thing) # Looks for thing at end of text'
  local result
  result=$(bashunit::coverage::is_executable_line "$input" 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_wildcard_case_with_comment() {
  local result
  result=$(bashunit::coverage::is_executable_line '    *) # fallback' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_done_with_file_redirect() {
  local result
  result=$(bashunit::coverage::is_executable_line '  done < /path/to/file' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_done_with_herestring() {
  local result
  # shellcheck disable=SC2016
  result=$(bashunit::coverage::is_executable_line '  done <<<"$var"' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_done_with_process_sub() {
  local result
  result=$(bashunit::coverage::is_executable_line '  done < <(some_cmd)' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_done_with_redirect_and_comment() {
  local result
  # shellcheck disable=SC2016
  result=$(bashunit::coverage::is_executable_line '  done < "$file" # read input' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_done_with_pipe() {
  local result
  result=$(bashunit::coverage::is_executable_line '  done | sort' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_done_with_fd_redirect() {
  local result
  result=$(bashunit::coverage::is_executable_line '  done 2>&1' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_done_with_background() {
  local result
  result=$(bashunit::coverage::is_executable_line '  done &' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

function test_coverage_is_executable_line_returns_false_for_done_with_append_redirect() {
  local result
  result=$(bashunit::coverage::is_executable_line '  done >> /tmp/out.log' 2 && echo "yes" || echo "no")
  assert_equals "no" "$result"
}

# --- bu_ends_with_continuation (#722) ---------------------------------------

function provide_line_ends() {
  bashunit::data_set 1 'echo foo \'
  bashunit::data_set 1 '  some_command --flag \'
  bashunit::data_set 0 'echo foo'
  bashunit::data_set 0 'echo foo \\'
  bashunit::data_set 1 'echo foo \\\'
  bashunit::data_set 0 'echo foo \ '
  bashunit::data_set 0 '# a trailing slash in a comment \'
  bashunit::data_set 0 ''
}

# @data_provider provide_line_ends
function test_coverage_knows_lines_that_go_on_in_the_next_one() {
  assert_same "$1" "$(printf '%s\n' "$2" |
    "$AWK" "$(bashunit::coverage::awk_rules)"'{ print bu_ends_with_continuation($0) }')"
}

# --- get_all_line_hits continuation propagation (#722) ----------------------

function test_coverage_get_all_line_hits_propagates_across_continuation_chain() {
  local dir
  dir=$(mktemp -d)
  _BASHUNIT_COVERAGE_DATA_FILE="${dir}/coverage.data"

  local src="${dir}/script.sh"
  printf '%s\n' 'echo start \' '  middle \' '  end' 'echo other' >"$src"

  # Start line (1) hit twice, standalone line (4) hit once.
  printf '%s\n' "${src}:1" "${src}:1" "${src}:4" >"$_BASHUNIT_COVERAGE_DATA_FILE"

  local result
  result=$(bashunit::coverage::get_all_line_hits "$src")

  local expected
  expected=$(printf '%s\n' "1:2" "2:2" "3:2" "4:1")

  rm -rf "$dir" 2>/dev/null || true
  _BASHUNIT_COVERAGE_DATA_FILE=""

  assert_equals "$expected" "$result"
}

function test_coverage_get_all_line_hits_does_not_propagate_without_continuation() {
  local dir
  dir=$(mktemp -d)
  _BASHUNIT_COVERAGE_DATA_FILE="${dir}/coverage.data"

  local src="${dir}/script.sh"
  printf '%s\n' 'echo one' 'echo two' >"$src"

  printf '%s\n' "${src}:1" >"$_BASHUNIT_COVERAGE_DATA_FILE"

  local result
  result=$(bashunit::coverage::get_all_line_hits "$src")

  rm -rf "$dir" 2>/dev/null || true
  _BASHUNIT_COVERAGE_DATA_FILE=""

  assert_equals "1:1" "$result"
}

# --- the case-pattern rule (#1055) ------------------------------------------

# A command substitution that closes at end of line used to be read as a case
# arm, which dropped it from the denominator.
function test_a_command_substitution_closing_the_line_is_executable() {
  assert_successful_code "$(bashunit::coverage::is_executable_line 'x=$(foo)' 1 && echo ok)"
}

function test_a_command_substitution_with_a_backslash_stays_executable() {
  local line='x=$(printf "%s\n")'
  assert_successful_code "$(bashunit::coverage::is_executable_line "$line" 1 && echo ok)"
}

function test_an_arithmetic_command_closing_the_line_is_executable() {
  assert_successful_code "$(bashunit::coverage::is_executable_line '((i++))' 1 && echo ok)"
}

function test_a_process_substitution_closing_the_line_is_executable() {
  local line='diff <(a) <(b)'
  assert_successful_code "$(bashunit::coverage::is_executable_line "$line" 1 && echo ok)"
}

# A real case arm is still a decision, not a statement: branch coverage
# accounts for it.
function test_a_case_arm_is_not_executable() {
  local ec=0
  bashunit::coverage::is_executable_line '  --option)' 1 || ec=$?

  assert_equals "1" "$ec"
}

function test_a_case_arm_with_a_trailing_comment_is_not_executable() {
  local ec=0
  bashunit::coverage::is_executable_line '  *) # fallthrough' 1 || ec=$?

  assert_equals "1" "$ec"
}

function test_a_case_arm_with_alternatives_is_not_executable() {
  local ec=0
  bashunit::coverage::is_executable_line '  a|b|c)' 1 || ec=$?

  assert_equals "1" "$ec"
}

# A statement that merely contains a paren and continues is untouched.
function test_a_statement_after_the_paren_is_executable() {
  local line='printf ")" >&2'
  assert_successful_code "$(bashunit::coverage::is_executable_line "$line" 1 && echo ok)"
}
