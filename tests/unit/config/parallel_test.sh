#!/usr/bin/env bash
# bashunit: no-parallel-tests

# shellcheck disable=SC2034

function set_up_before_script() {
  _TEST_TEMP_DIR=""
  _ORIGINAL_TEMP_DIR_PARALLEL=""
  _ORIGINAL_TEMP_FILE_STOP=""
}

function set_up() {
  original_parallel_run=$BASHUNIT_PARALLEL_RUN
  export BASHUNIT_PARALLEL_RUN=true
  # Start each test unresolved so is_enabled recomputes from the per-test
  # env/OS mocks (the global persists across tests in this no-parallel file).
  _BASHUNIT_PARALLEL_ENABLED=""

  # Create isolated temp directory for tests
  _TEST_TEMP_DIR=$(mktemp -d)

  # Save and override global temp paths
  _ORIGINAL_TEMP_DIR_PARALLEL="${TEMP_DIR_PARALLEL_TEST_SUITE:-}"
  _ORIGINAL_TEMP_FILE_STOP="${TEMP_FILE_PARALLEL_STOP_ON_FAILURE:-}"

  # Mirrors the production shape "<tmp>/bashunit/parallel/<os>/<token>": the
  # cleanup guard requires the token segment, because the per-OS parent is
  # shared between concurrent runs and deleting it takes their data too (#1165).
  export TEMP_DIR_PARALLEL_TEST_SUITE="$_TEST_TEMP_DIR/bashunit/parallel/OSX/suite"
  export TEMP_FILE_PARALLEL_STOP_ON_FAILURE="$_TEST_TEMP_DIR/stop_on_failure"
}

function tear_down() {
  export BASHUNIT_PARALLEL_RUN=$original_parallel_run

  # Clean up test temp directory
  if [ -d "$_TEST_TEMP_DIR" ]; then
    rm -rf "$_TEST_TEMP_DIR"
  fi

  # Restore original paths
  export TEMP_DIR_PARALLEL_TEST_SUITE="$_ORIGINAL_TEMP_DIR_PARALLEL"
  export TEMP_FILE_PARALLEL_STOP_ON_FAILURE="$_ORIGINAL_TEMP_FILE_STOP"
}

# === wait_for_job_slot tests ===

function test_wait_for_job_slot_returns_immediately_when_no_limit() {
  export BASHUNIT_PARALLEL_JOBS=0

  bashunit::runner::wait_for_job_slot

  assert_successful_code "$?"
}

function test_wait_for_job_slot_returns_immediately_when_under_limit() {
  export BASHUNIT_PARALLEL_JOBS=10

  bashunit::runner::wait_for_job_slot

  assert_successful_code "$?"
}

function test_supports_wait_n_matches_running_bash_version() {
  local major="${BASH_VERSINFO[0]:-0}"
  local minor="${BASH_VERSINFO[1]:-0}"
  local expected_rc=1
  if [ "$major" -gt 4 ] || { [ "$major" -eq 4 ] && [ "$minor" -ge 3 ]; }; then
    expected_rc=0
  fi

  local actual_rc=0
  bashunit::runner::_supports_wait_n || actual_rc=$?
  assert_same "$expected_rc" "$actual_rc"
}

function test_wait_for_job_slot_releases_when_background_job_finishes() {
  export BASHUNIT_PARALLEL_JOBS=1

  # Launch a short-lived job, occupy the only slot, then call wait_for_job_slot.
  # On Bash 4.3+ this exercises the `wait -n` path; on Bash 3.x the poll path.
  (sleep 0.1) &
  bashunit::runner::wait_for_job_slot

  assert_successful_code "$?"
}

function test_count_running_jobs_reflects_started_jobs() {
  bashunit::runner::_count_running_jobs
  local before=$_BASHUNIT_RUNNER_RUNNING_JOBS_OUT

  sleep 30 &
  local p1=$!
  sleep 30 &
  local p2=$!

  bashunit::runner::_count_running_jobs
  local after=$_BASHUNIT_RUNNER_RUNNING_JOBS_OUT

  kill "$p1" "$p2" 2>/dev/null || true
  wait "$p1" "$p2" 2>/dev/null || true

  assert_same "2" "$((after - before))"
}

function test_count_running_jobs_is_zero_with_no_background_jobs() {
  # A fresh subshell has no running jobs, so the count must be exactly 0.
  local out
  out=$(bashunit::runner::_count_running_jobs && echo "$_BASHUNIT_RUNNER_RUNNING_JOBS_OUT")

  assert_same "0" "$out"
}

# === is_enabled tests ===

function test_parallel_enabled_on_windows() {
  bashunit::mock bashunit::check_os::is_windows mock_true
  bashunit::mock bashunit::check_os::is_macos mock_false
  bashunit::mock bashunit::check_os::is_ubuntu mock_false

  assert_successful_code "$(bashunit::parallel::is_enabled)"
}

function test_parallel_enabled_on_macos() {
  bashunit::mock bashunit::check_os::is_windows mock_false
  bashunit::mock bashunit::check_os::is_macos mock_true
  bashunit::mock bashunit::check_os::is_ubuntu mock_false

  assert_successful_code "$(bashunit::parallel::is_enabled)"
}

function test_parallel_enabled_on_ubuntu() {
  bashunit::mock bashunit::check_os::is_windows mock_false
  bashunit::mock bashunit::check_os::is_macos mock_false
  bashunit::mock bashunit::check_os::is_ubuntu mock_true
  bashunit::mock bashunit::check_os::is_alpine mock_false

  assert_successful_code "$(bashunit::parallel::is_enabled)"
}

function test_parallel_enabled_on_alpine() {
  bashunit::mock bashunit::check_os::is_windows mock_false
  bashunit::mock bashunit::check_os::is_macos mock_false
  bashunit::mock bashunit::check_os::is_ubuntu mock_false
  bashunit::mock bashunit::check_os::is_alpine mock_true

  assert_successful_code "$(bashunit::parallel::is_enabled)"
}

function test_parallel_disabled_when_env_false() {
  export BASHUNIT_PARALLEL_RUN=false

  bashunit::mock bashunit::check_os::is_macos mock_true

  assert_general_error "$(bashunit::parallel::is_enabled)"
}

function test_parallel_disabled_on_unsupported_os() {
  bashunit::mock bashunit::check_os::is_windows mock_false
  bashunit::mock bashunit::check_os::is_macos mock_false
  bashunit::mock bashunit::check_os::is_ubuntu mock_false
  bashunit::mock bashunit::check_os::is_alpine mock_false

  assert_general_error "$(bashunit::parallel::is_enabled)"
}

function test_resolve_enabled_caches_true_for_supported_os() {
  _BASHUNIT_PARALLEL_ENABLED=""
  bashunit::mock bashunit::check_os::is_macos mock_true

  bashunit::parallel::resolve_enabled

  assert_same "true" "$_BASHUNIT_PARALLEL_ENABLED"
}

function test_resolve_enabled_caches_false_when_env_off() {
  _BASHUNIT_PARALLEL_ENABLED=""
  export BASHUNIT_PARALLEL_RUN=false
  bashunit::mock bashunit::check_os::is_macos mock_true

  bashunit::parallel::resolve_enabled

  assert_same "false" "$_BASHUNIT_PARALLEL_ENABLED"
}

function test_is_enabled_reads_resolved_global_without_recomputing() {
  # A cached "true" wins even when the live OS checks would say false,
  # proving is_enabled is a pure global read once resolved.
  _BASHUNIT_PARALLEL_ENABLED=true
  bashunit::mock bashunit::check_os::is_windows mock_false
  bashunit::mock bashunit::check_os::is_macos mock_false
  bashunit::mock bashunit::check_os::is_ubuntu mock_false
  bashunit::mock bashunit::check_os::is_alpine mock_false

  assert_successful_code "$(bashunit::parallel::is_enabled)"
}

# === init/cleanup tests ===

function test_init_creates_temp_directory() {
  bashunit::parallel::init

  assert_directory_exists "$TEMP_DIR_PARALLEL_TEST_SUITE"
}

function test_cleanup_removes_temp_directory() {
  mkdir -p "$TEMP_DIR_PARALLEL_TEST_SUITE"

  bashunit::parallel::cleanup

  assert_directory_not_exists "$TEMP_DIR_PARALLEL_TEST_SUITE"
}

# The per-OS parent is shared by every concurrent run, and the guard used to
# accept it because it only looked for "/bashunit/parallel/" anywhere in the
# path. A run whose random token came out empty would resolve there and take
# every other run's suite directory with it (#1165).
function test_cleanup_refuses_the_shared_per_os_parent() {
  local parent="$_TEST_TEMP_DIR/bashunit/parallel/OSX"
  local sibling="$parent/another_run"
  mkdir -p "$sibling"
  export TEMP_DIR_PARALLEL_TEST_SUITE="$parent"

  local rc=0
  bashunit::parallel::cleanup >/dev/null 2>&1 || rc=$?

  assert_same 1 "$rc"
  assert_directory_exists "$sibling"
}


function test_cleanup_refuses_path_outside_bashunit_parallel() {
  local unsafe_dir="$_TEST_TEMP_DIR/not_bashunit"
  mkdir -p "$unsafe_dir"
  export TEMP_DIR_PARALLEL_TEST_SUITE="$unsafe_dir"

  local rc=0
  bashunit::parallel::cleanup || rc=$?

  assert_same "1" "$rc"
  assert_directory_exists "$unsafe_dir"
}

# === stop_on_failure tests ===

function test_mark_stop_on_failure_creates_file() {
  bashunit::parallel::mark_stop_on_failure

  assert_file_exists "$TEMP_FILE_PARALLEL_STOP_ON_FAILURE"
}

function test_must_stop_on_failure_returns_true_when_file_exists() {
  touch "$TEMP_FILE_PARALLEL_STOP_ON_FAILURE"

  assert_successful_code "$(bashunit::parallel::must_stop_on_failure)"
}

function test_must_stop_on_failure_returns_false_when_no_file() {
  rm -f "$TEMP_FILE_PARALLEL_STOP_ON_FAILURE"

  assert_general_error "$(bashunit::parallel::must_stop_on_failure)"
}

# === aggregate_parallel_results tests ===

function _create_result_file() {
  local dir="$1"
  local filename="$2"
  local content="$3"

  mkdir -p "$dir"
  echo "$content" >"$dir/$filename"
}

function test_aggregate_reads_the_last_nonempty_line_with_or_without_a_final_newline() {
  local dir="$TEMP_DIR_PARALLEL_TEST_SUITE/file"
  local payload='##ASSERTIONS_FAILED=0##ASSERTIONS_PASSED=3##TEST_EXIT_CODE=0##'
  mkdir -p "$dir"
  printf '%s\n%s\n\n' 'diagnostic' "$payload" >"$dir/1.result"
  printf '%s\n%s' 'diagnostic' "$payload" >"$dir/2.result"

  local passed
  passed=$(
    bashunit::state::aggregate_parallel_results "$TEMP_DIR_PARALLEL_TEST_SUITE"
    echo "$_BASHUNIT_ASSERTIONS_PASSED"
  )
  assert_same 6 "$passed"
}

function test_aggregate_fails_a_test_that_went_on_after_an_error() {
  local dir="$TEMP_DIR_PARALLEL_TEST_SUITE/file"
  local payload='##ASSERTIONS_FAILED=0##ASSERTIONS_PASSED=1##TEST_EXIT_CODE=0##TEST_RETRIES=0##'
  _create_result_file "$dir" 1.result "$payload"
  _create_result_file "$dir" 2.result "${payload}TEST_RUNTIME_ERROR=0##"
  _create_result_file "$dir" 3.result "${payload}TEST_RUNTIME_ERROR=1##"

  local counts
  counts=$(
    _BASHUNIT_TESTS_PASSED=0 _BASHUNIT_TESTS_FAILED=0
    bashunit::state::aggregate_parallel_results "$TEMP_DIR_PARALLEL_TEST_SUITE"
    echo "$_BASHUNIT_TESTS_PASSED passed, $_BASHUNIT_TESTS_FAILED failed"
  )
  assert_same "2 passed, 1 failed" "$counts"
}

function test_aggregate_handles_no_result_files() {
  mkdir -p "$TEMP_DIR_PARALLEL_TEST_SUITE/script1"

  local output
  output=$(bashunit::state::aggregate_parallel_results "$TEMP_DIR_PARALLEL_TEST_SUITE")

  assert_contains "No tests found" "$output"
}

function test_aggregate_sets_passed_assertion_count() {
  _create_result_file "$TEMP_DIR_PARALLEL_TEST_SUITE/script1" "test1.result" \
    "##ASSERTIONS_PASSED=5##ASSERTIONS_FAILED=0##TEST_EXIT_CODE=0##"

  # Run in subshell to isolate state changes
  local passed
  passed=$(
    bashunit::state::aggregate_parallel_results "$TEMP_DIR_PARALLEL_TEST_SUITE" >/dev/null
    echo "$_BASHUNIT_ASSERTIONS_PASSED"
  )

  assert_same "5" "$passed"
}

function test_aggregate_sets_failed_assertion_count() {
  _create_result_file "$TEMP_DIR_PARALLEL_TEST_SUITE/script1" "test1.result" \
    "##ASSERTIONS_PASSED=3##ASSERTIONS_FAILED=2##TEST_EXIT_CODE=0##"

  local failed
  failed=$(
    bashunit::state::aggregate_parallel_results "$TEMP_DIR_PARALLEL_TEST_SUITE" >/dev/null
    echo "$_BASHUNIT_ASSERTIONS_FAILED"
  )

  assert_same "2" "$failed"
}

function test_aggregate_sets_skipped_assertion_count() {
  _create_result_file "$TEMP_DIR_PARALLEL_TEST_SUITE/script1" "test1.result" \
    "##ASSERTIONS_PASSED=0##ASSERTIONS_FAILED=0##ASSERTIONS_SKIPPED=3##TEST_EXIT_CODE=0##"

  local skipped
  skipped=$(
    bashunit::state::aggregate_parallel_results "$TEMP_DIR_PARALLEL_TEST_SUITE" >/dev/null
    echo "$_BASHUNIT_ASSERTIONS_SKIPPED"
  )

  assert_same "3" "$skipped"
}

function test_aggregate_sets_incomplete_assertion_count() {
  _create_result_file "$TEMP_DIR_PARALLEL_TEST_SUITE/script1" "test1.result" \
    "##ASSERTIONS_PASSED=0##ASSERTIONS_FAILED=0##ASSERTIONS_INCOMPLETE=2##TEST_EXIT_CODE=0##"

  local incomplete
  incomplete=$(
    bashunit::state::aggregate_parallel_results "$TEMP_DIR_PARALLEL_TEST_SUITE" >/dev/null
    echo "$_BASHUNIT_ASSERTIONS_INCOMPLETE"
  )

  assert_same "2" "$incomplete"
}

function test_aggregate_sets_snapshot_assertion_count() {
  _create_result_file "$TEMP_DIR_PARALLEL_TEST_SUITE/script1" "test1.result" \
    "##ASSERTIONS_PASSED=0##ASSERTIONS_FAILED=0##ASSERTIONS_SNAPSHOT=4##TEST_EXIT_CODE=0##"

  local snapshot
  snapshot=$(
    bashunit::state::aggregate_parallel_results "$TEMP_DIR_PARALLEL_TEST_SUITE" >/dev/null
    echo "$_BASHUNIT_ASSERTIONS_SNAPSHOT"
  )

  assert_same "4" "$snapshot"
}

# A .result file that never received the encoded payload leaves every ##KEY=
# strip a no-op, so the raw text would reach $(( )) and abort the aggregation
# with an arithmetic syntax error. It must degrade to zeros and count as failed.
function test_aggregate_treats_an_unparseable_result_file_as_a_failed_test() {
  _create_result_file "$TEMP_DIR_PARALLEL_TEST_SUITE/script1" "test1.result" \
    "bash: line 3: syntax error near unexpected token"

  # get_tests_failed is cumulative for the whole run, so assert the delta this
  # aggregation adds — an absolute value would also count any earlier failure.
  local before
  before=$(bashunit::state::get_tests_failed)

  local result passed failed tests_failed
  result=$(
    bashunit::state::aggregate_parallel_results "$TEMP_DIR_PARALLEL_TEST_SUITE" >/dev/null
    echo "$_BASHUNIT_ASSERTIONS_PASSED $_BASHUNIT_ASSERTIONS_FAILED $(bashunit::state::get_tests_failed)"
  )
  IFS=' ' read -r passed failed tests_failed <<EOF
$result
EOF

  assert_same "0" "$passed"
  assert_same "0" "$failed"
  assert_same "1" "$((tests_failed - before))"
}

function test_aggregate_sums_multiple_result_files() {
  _create_result_file "$TEMP_DIR_PARALLEL_TEST_SUITE/script1" "test1.result" \
    "##ASSERTIONS_PASSED=5##ASSERTIONS_FAILED=1##TEST_EXIT_CODE=0##"
  _create_result_file "$TEMP_DIR_PARALLEL_TEST_SUITE/script1" "test2.result" \
    "##ASSERTIONS_PASSED=3##ASSERTIONS_FAILED=2##TEST_EXIT_CODE=0##"

  local result passed failed
  result=$(
    bashunit::state::aggregate_parallel_results "$TEMP_DIR_PARALLEL_TEST_SUITE" >/dev/null
    echo "$_BASHUNIT_ASSERTIONS_PASSED $_BASHUNIT_ASSERTIONS_FAILED"
  )
  IFS=' ' read -r passed failed <<EOF
$result
EOF

  assert_same "8" "$passed"
  assert_same "3" "$failed"
}

# A retried-then-passed worker carries its retry count in the payload, because
# the parent re-derives every status from the .result file and would otherwise
# record a plain pass.
function test_aggregate_counts_a_retried_pass_as_flaky() {
  _create_result_file "$TEMP_DIR_PARALLEL_TEST_SUITE/script1" "test1.result" \
    "##ASSERTIONS_PASSED=1##ASSERTIONS_FAILED=0##TEST_EXIT_CODE=0##TEST_RETRIES=2##"

  local before
  before=$(bashunit::state::get_tests_flaky)

  local flaky
  flaky=$(
    bashunit::state::aggregate_parallel_results "$TEMP_DIR_PARALLEL_TEST_SUITE" >/dev/null
    bashunit::state::get_tests_flaky
  )

  assert_same "1" "$((flaky - before))"
}

function test_aggregate_does_not_count_a_first_try_pass_as_flaky() {
  _create_result_file "$TEMP_DIR_PARALLEL_TEST_SUITE/script1" "test1.result" \
    "##ASSERTIONS_PASSED=1##ASSERTIONS_FAILED=0##TEST_EXIT_CODE=0##TEST_RETRIES=0##"

  local before
  before=$(bashunit::state::get_tests_flaky)

  local flaky
  flaky=$(
    bashunit::state::aggregate_parallel_results "$TEMP_DIR_PARALLEL_TEST_SUITE" >/dev/null
    bashunit::state::get_tests_flaky
  )

  assert_same "0" "$((flaky - before))"
}

# A payload predating the field leaves the ##TEST_RETRIES= strip a no-op, which
# would hand the numeric guard arbitrary text and mark every test failed.
function test_aggregate_treats_a_payload_without_the_retry_field_as_a_plain_pass() {
  _create_result_file "$TEMP_DIR_PARALLEL_TEST_SUITE/script1" "test1.result" \
    "##ASSERTIONS_PASSED=1##ASSERTIONS_FAILED=0##TEST_EXIT_CODE=0##"

  local before_flaky before_failed
  before_flaky=$(bashunit::state::get_tests_flaky)
  before_failed=$(bashunit::state::get_tests_failed)

  local counts
  counts=$(
    bashunit::state::aggregate_parallel_results "$TEMP_DIR_PARALLEL_TEST_SUITE" >/dev/null
    printf '%s %s' "$(bashunit::state::get_tests_flaky)" "$(bashunit::state::get_tests_failed)"
  )

  assert_same "0" "$((${counts%% *} - before_flaky))"
  assert_same "0" "$((${counts##* } - before_failed))"
}
