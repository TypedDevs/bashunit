#!/usr/bin/env bash
# shellcheck disable=SC2317

function set_up() {
  RERUN_TMP_DIR="$(bashunit::temp_dir)/rerun_$$_${RANDOM}"
  mkdir -p "$RERUN_TMP_DIR"
  export BASHUNIT_RERUN_CACHE_DIR="$RERUN_TMP_DIR/.bashunit"
  RERUN_FAILED_OUTPUT_PATH="$RERUN_TMP_DIR/collected"
  RERUN_RAN_OUTPUT_PATH="$RERUN_TMP_DIR/ran"
  : >"$RERUN_FAILED_OUTPUT_PATH"
  : >"$RERUN_RAN_OUTPUT_PATH"
  _BASHUNIT_RERUN_ENTRIES=""
  _BASHUNIT_RERUN_FULL_RUN=false
}

function tear_down() {
  rm -rf "$RERUN_TMP_DIR"
  unset BASHUNIT_RERUN_CACHE_DIR
  unset BASHUNIT_RERUN_FAILED
}

function test_cache_file_defaults_under_dot_bashunit() {
  unset BASHUNIT_RERUN_CACHE_DIR
  assert_same ".bashunit/last-failed" "$(bashunit::rerun::cache_file)"
}

function test_cache_file_honours_override_dir() {
  assert_same "$RERUN_TMP_DIR/.bashunit/last-failed" "$(bashunit::rerun::cache_file)"
}

function test_is_enabled_reflects_env_flag() {
  export BASHUNIT_RERUN_FAILED=true
  local rc=0
  bashunit::rerun::is_enabled || rc=$?
  assert_same 0 "$rc"

  export BASHUNIT_RERUN_FAILED=false
  rc=0
  bashunit::rerun::is_enabled || rc=$?
  assert_same 1 "$rc"
}

function test_persist_writes_deduped_entries_to_cache() {
  printf '%s\n' \
    "tests/a_test.sh:test_one" \
    "tests/a_test.sh:test_one" \
    "tests/b_test.sh:test_two" >"$RERUN_FAILED_OUTPUT_PATH"

  bashunit::rerun::persist

  local cache
  cache="$(bashunit::rerun::cache_file)"
  assert_file_exists "$cache"
  assert_same "tests/a_test.sh:test_one
tests/b_test.sh:test_two" "$(cat "$cache")"
}

function test_persist_truncates_cache_on_green_run() {
  local cache
  cache="$(bashunit::rerun::cache_file)"
  mkdir -p "$(dirname "$cache")"
  printf 'tests/a_test.sh:test_one\n' >"$cache"

  : >"$RERUN_FAILED_OUTPUT_PATH" # no failures collected
  printf 'tests/a_test.sh:test_one\n' >"$RERUN_RAN_OUTPUT_PATH"

  bashunit::rerun::persist

  assert_empty "$(cat "$cache")"
}

function test_persist_keeps_failures_the_run_did_not_execute() {
  local cache
  cache="$(bashunit::rerun::cache_file)"
  mkdir -p "${cache%/*}"
  printf 'tests/a_test.sh:test_one\n' >"$cache"
  printf 'tests/b_test.sh:test_two\n' >"$RERUN_RAN_OUTPUT_PATH"

  bashunit::rerun::persist

  assert_same 'tests/a_test.sh:test_one' "$(cat "$cache")"
}

function provide_missing_rerun_execution_metadata() {
  bashunit::data_set empty
  bashunit::data_set unset
  bashunit::data_set missing
}

# @data_provider provide_missing_rerun_execution_metadata
function test_persist_keeps_failures_when_no_tests_ran() {
  local cache
  cache="$(bashunit::rerun::cache_file)"
  mkdir -p "${cache%/*}"
  printf 'tests/a_test.sh:test_one\n' >"$cache"
  case "$1" in
  unset) unset RERUN_RAN_OUTPUT_PATH ;;
  missing) RERUN_RAN_OUTPUT_PATH="$RERUN_TMP_DIR/missing" ;;
  esac

  bashunit::rerun::persist

  assert_same 'tests/a_test.sh:test_one' "$(cat "$cache")"
}

function test_persist_compares_paths_against_the_launch_directory() {
  local cache
  cache="$(bashunit::rerun::cache_file)"
  mkdir -p "${cache%/*}"
  printf '%s/tests/a_test.sh:test_one\n' "$BASHUNIT_WORKING_DIR" >"$cache"
  printf 'tests/a_test.sh:test_one\n' >"$RERUN_RAN_OUTPUT_PATH"

  (cd "$RERUN_TMP_DIR" && bashunit::rerun::persist)

  assert_empty "$(cat "$cache")"
}

function test_persist_merges_unexecuted_and_new_failures_in_first_seen_order() {
  local cache
  cache="$(bashunit::rerun::cache_file)"
  mkdir -p "${cache%/*}"
  printf '%s\n' tests/a_test.sh:test_one tests/b_test.sh:test_two tests/a_test.sh:test_one >"$cache"
  printf '%s\n' tests/a_test.sh:test_one tests/c_test.sh:test_three >"$RERUN_RAN_OUTPUT_PATH"
  printf '%s\n' tests/c_test.sh:test_three tests/c_test.sh:test_three tests/a_test.sh:test_one \
    >"$RERUN_FAILED_OUTPUT_PATH"

  bashunit::rerun::persist

  assert_same $'tests/b_test.sh:test_two\ntests/c_test.sh:test_three\ntests/a_test.sh:test_one' "$(cat "$cache")"
}

# Two runs in one folder can end at the same time. Writing into the file that the
# other one is reading or writing garbles it.
function test_persist_replaces_the_cache_instead_of_writing_into_it() {
  local cache
  cache="$(bashunit::rerun::cache_file)"
  mkdir -p "${cache%/*}"
  printf 'tests/a_test.sh:test_one\n' >"$cache"
  ln "$cache" "$RERUN_TMP_DIR/open_in_another_run"
  printf 'tests/b_test.sh:test_two\n' >"$RERUN_FAILED_OUTPUT_PATH"

  bashunit::rerun::persist

  assert_same 'tests/a_test.sh:test_one' "$(cat "$RERUN_TMP_DIR/open_in_another_run")"
  assert_same $'tests/a_test.sh:test_one\ntests/b_test.sh:test_two' "$(cat "$cache")"
  assert_same "last-failed" "$(ls "${cache%/*}")"
}

function _cache_with_one_old_and_one_new_failure() {
  CACHE="$(bashunit::rerun::cache_file)"
  mkdir -p "${CACHE%/*}"
  printf 'tests/a_test.sh:test_one\n' >"$CACHE"
  printf 'tests/b_test.sh:test_two\n' >"$RERUN_FAILED_OUTPUT_PATH"
}

function test_persist_keeps_a_cache_that_is_a_link() {
  if bashunit::check_os::is_windows; then
    bashunit::skip "Git Bash copies instead of linking" && return
  fi
  _cache_with_one_old_and_one_new_failure
  mv "$CACHE" "$RERUN_TMP_DIR/target"
  ln -s "$RERUN_TMP_DIR/target" "$CACHE"

  bashunit::rerun::persist

  assert_same $'tests/a_test.sh:test_one\ntests/b_test.sh:test_two' "$(cat "$RERUN_TMP_DIR/target")"
}

# After a run as root in a container, the user on the host still has to be able to
# update the file.
function test_persist_keeps_the_owner_of_the_cache() {
  if [ "$EUID" -ne 0 ]; then
    bashunit::skip "only root can give files away" && return
  fi
  _cache_with_one_old_and_one_new_failure
  chown 12345 "$CACHE"

  bashunit::rerun::persist

  assert_contains " 12345 " "$(ls -ln "$CACHE")"
  assert_same $'tests/a_test.sh:test_one\ntests/b_test.sh:test_two' "$(cat "$CACHE")"
}

# For example in a folder without write permission. A directory in the way also
# stops root.
function test_persist_updates_the_cache_when_it_cannot_create_a_new_file() {
  _cache_with_one_old_and_one_new_failure
  mkdir "$CACHE.$$"

  bashunit::rerun::persist

  assert_same $'tests/a_test.sh:test_one\ntests/b_test.sh:test_two' "$(cat "$CACHE")"
}

function test_persist_puts_nothing_into_a_directory_with_the_name_of_the_cache() {
  local cache output
  cache="$(bashunit::rerun::cache_file)"
  mkdir -p "$cache"
  printf 'tests/a_test.sh:test_one\n' >"$RERUN_FAILED_OUTPUT_PATH"

  output=$(bashunit::rerun::persist 2>&1)

  assert_empty "$output"
  assert_empty "$(ls -A "$cache")"
}

function test_persist_ignores_an_unwritable_cache_without_output() {
  local cache output
  cache="$(bashunit::rerun::cache_file)"
  mkdir -p "${cache%/*}"
  printf 'tests/a_test.sh:test_one\n' >"$cache"
  printf 'tests/a_test.sh:test_one\n' >"$RERUN_RAN_OUTPUT_PATH"
  chmod 444 "$cache"
  if [ -w "$cache" ]; then
    chmod 644 "$cache"
    bashunit::skip 'the current user can write a 444 file'
    return
  fi

  output=$(bashunit::rerun::persist 2>&1)
  chmod 644 "$cache"

  assert_empty "$output"
  assert_same 'tests/a_test.sh:test_one' "$(cat "$cache")"
}

function test_record_ran_ignores_an_unwritable_collector_without_output() {
  printf blocked >"$RERUN_TMP_DIR/blocked"
  RERUN_RAN_OUTPUT_PATH="$RERUN_TMP_DIR/blocked/ran"
  local output

  output=$(bashunit::rerun::record_ran tests/a_test.sh test_one 2>&1)

  assert_empty "$output"
}

function test_load_and_has_entries() {
  local cache
  cache="$(bashunit::rerun::cache_file)"
  mkdir -p "$(dirname "$cache")"
  printf 'tests/a_test.sh:test_one\ntests/b_test.sh:test_two\n' >"$cache"

  bashunit::rerun::load

  local rc=0
  bashunit::rerun::has_entries || rc=$?
  assert_same 0 "$rc"
}

function test_has_entries_false_when_cache_missing() {
  bashunit::rerun::load
  local rc=0
  bashunit::rerun::has_entries || rc=$?
  assert_same 1 "$rc"
}

function test_files_returns_distinct_test_files() {
  local cache
  cache="$(bashunit::rerun::cache_file)"
  mkdir -p "$(dirname "$cache")"
  printf 'tests/a_test.sh:test_one\ntests/a_test.sh:test_two\ntests/b_test.sh:test_three\n' >"$cache"

  bashunit::rerun::load

  assert_same "tests/a_test.sh
tests/b_test.sh" "$(bashunit::rerun::files)"
}

function test_allows_only_recorded_pairs() {
  local cache
  cache="$(bashunit::rerun::cache_file)"
  mkdir -p "$(dirname "$cache")"
  printf 'tests/a_test.sh:test_one\n' >"$cache"

  bashunit::rerun::load

  local rc=0
  bashunit::rerun::allows "tests/a_test.sh" "test_one" || rc=$?
  assert_same 0 "$rc"

  rc=0
  bashunit::rerun::allows "tests/a_test.sh" "test_other" || rc=$?
  assert_same 1 "$rc"
}

function test_filter_functions_keeps_only_allowed() {
  local cache
  cache="$(bashunit::rerun::cache_file)"
  mkdir -p "$(dirname "$cache")"
  printf 'tests/a_test.sh:test_one\ntests/a_test.sh:test_three\n' >"$cache"

  bashunit::rerun::load

  assert_same "test_one test_three" \
    "$(bashunit::rerun::filter_functions "tests/a_test.sh" "test_one test_two test_three")"
}

# Writes a cache and loads it.
function _rerun_cache_with() {
  local cache
  cache="$(bashunit::rerun::cache_file)"
  mkdir -p "$(dirname "$cache")"
  printf '%s' "$1" >"$cache"
  bashunit::rerun::load
}

function test_order_files_puts_recorded_files_first() {
  _rerun_cache_with 'tests/c_test.sh:test_three
tests/a_test.sh:test_one
'

  assert_same "tests/c_test.sh
tests/a_test.sh
tests/b_test.sh" \
    "$(bashunit::rerun::order_files tests/a_test.sh tests/b_test.sh tests/c_test.sh)"
}

function test_order_files_keeps_every_file_exactly_once() {
  _rerun_cache_with 'tests/a_test.sh:test_one
tests/a_test.sh:test_two
'

  assert_same "tests/a_test.sh
tests/b_test.sh" "$(bashunit::rerun::order_files tests/a_test.sh tests/b_test.sh)"
}

function test_order_files_ignores_recorded_files_this_run_did_not_discover() {
  _rerun_cache_with 'tests/gone_test.sh:test_gone
tests/b_test.sh:test_two
'

  assert_same "tests/b_test.sh
tests/a_test.sh" "$(bashunit::rerun::order_files tests/a_test.sh tests/b_test.sh)"
}

function test_order_files_is_a_no_op_without_a_cache() {
  _rerun_cache_with ''

  assert_same "tests/a_test.sh
tests/b_test.sh" "$(bashunit::rerun::order_files tests/a_test.sh tests/b_test.sh)"
}

function test_order_functions_puts_recorded_functions_first_in_recorded_order() {
  _rerun_cache_with 'tests/a_test.sh:test_three
tests/a_test.sh:test_one
'

  assert_same "test_three test_one test_two" \
    "$(bashunit::rerun::order_functions "tests/a_test.sh" "test_one test_two test_three")"
}

function test_order_functions_ignores_entries_recorded_for_another_file() {
  _rerun_cache_with 'tests/b_test.sh:test_two
'

  assert_same "test_one test_two" \
    "$(bashunit::rerun::order_functions "tests/a_test.sh" "test_one test_two")"
}

function test_order_functions_is_a_no_op_without_a_cache() {
  _rerun_cache_with ''

  assert_same "test_one test_two" \
    "$(bashunit::rerun::order_functions "tests/a_test.sh" "test_one test_two")"
}

function provide_full_run_persist_guards() {
  bashunit::data_set 1 ran
  bashunit::data_set 0 empty
}

# @data_provider provide_full_run_persist_guards
function test_full_run_does_not_clear_history_without_successful_execution() {
  mkdir -p "$BASHUNIT_RERUN_CACHE_DIR"
  printf '%s\n' 'deleted_test.sh:test_old' >"$BASHUNIT_RERUN_CACHE_DIR/last-failed"
  _BASHUNIT_RERUN_FULL_RUN=true
  if [ "$2" = ran ]; then
    bashunit::rerun::record_ran tests/pass_test.sh test_pass
  fi
  bashunit::rerun::persist "$1"
  assert_same 'deleted_test.sh:test_old' "$(cat "$BASHUNIT_RERUN_CACHE_DIR/last-failed")"
}

# On Bash 3.0, BASH_COMMAND is the command of the trap itself.
function _trap_knows_the_next_command() {
  case "$(trap 'printf "%s\n" "$BASH_COMMAND"' DEBUG; : the next command)" in
  *"the next command"*) return 0 ;;
  esac
  return 1
}

# Another run in the same folder replaces the cache between the check for the file and the
# read. On a folder that Docker shares, it is gone for a moment. The trap runs right before
# the command that reads.
# Arguments: $1 - the file, $2 - "back" when it is there again after the read, $@ - the command
function _while_the_cache_disappears() {
  _RERUN_RACE_FILE=$1 _RERUN_RACE_END=$2
  shift 2
  set -T
  trap 'case "$BASH_COMMAND" in
    *"\$CAT\" \"\$cache"*)
      if [ -f "$_RERUN_RACE_FILE" ] && [ ! -e "$_RERUN_RACE_FILE.gone" ]; then
        mv "$_RERUN_RACE_FILE" "$_RERUN_RACE_FILE.gone"
      fi ;;
    "[ -f "*) if [ "$_RERUN_RACE_END" = back ] && [ -e "$_RERUN_RACE_FILE.gone" ]; then
        cp "$_RERUN_RACE_FILE.gone" "$_RERUN_RACE_FILE"
      fi ;;
  esac' DEBUG
  "$@"
}

function test_persist_counts_a_cache_that_disappears_as_empty() {
  bashunit::skip_unless _trap_knows_the_next_command "a trap of this Bash does not know the next command"
  local cache="$BASHUNIT_RERUN_CACHE_DIR/last-failed"
  mkdir -p "$BASHUNIT_RERUN_CACHE_DIR"
  printf 'a_test.sh:test_old\n' >"$cache"
  printf 'b_test.sh:test_new\n' >"$RERUN_FAILED_OUTPUT_PATH"

  assert_empty "$(_while_the_cache_disappears "$cache" gone bashunit::rerun::persist 2>&1)"

  assert_file_exists "$cache.gone"
  assert_same 'b_test.sh:test_new' "$(cat "$cache")"
}

function test_persist_keeps_the_entries_of_a_cache_that_is_back() {
  bashunit::skip_unless _trap_knows_the_next_command "a trap of this Bash does not know the next command"
  local cache="$BASHUNIT_RERUN_CACHE_DIR/last-failed"
  mkdir -p "$BASHUNIT_RERUN_CACHE_DIR"
  printf 'a_test.sh:test_old\n' >"$cache"
  printf 'b_test.sh:test_new\n' >"$RERUN_FAILED_OUTPUT_PATH"

  assert_empty "$(_while_the_cache_disappears "$cache" back bashunit::rerun::persist 2>&1)"

  assert_file_exists "$cache.gone"
  assert_same $'a_test.sh:test_old\nb_test.sh:test_new' "$(cat "$cache")"
}

function test_load_counts_a_cache_that_disappears_as_empty() {
  bashunit::skip_unless _trap_knows_the_next_command "a trap of this Bash does not know the next command"
  local cache="$BASHUNIT_RERUN_CACHE_DIR/last-failed" status=0
  mkdir -p "$BASHUNIT_RERUN_CACHE_DIR"
  printf 'a_test.sh:test_old\n' >"$cache"

  (_while_the_cache_disappears "$cache" gone bashunit::rerun::load) || status=$?

  assert_file_exists "$cache.gone"
  assert_same 0 "$status"
}

# The options are read under `set -e`, and the caller has to print the error.
function test_load_returns_when_it_cannot_read_the_cache_under_errexit() {
  mkdir -p "$BASHUNIT_RERUN_CACHE_DIR"
  printf 'a_test.sh:test_old\n' >"$BASHUNIT_RERUN_CACHE_DIR/last-failed"
  chmod 000 "$BASHUNIT_RERUN_CACHE_DIR/last-failed"
  if [ -r "$BASHUNIT_RERUN_CACHE_DIR/last-failed" ]; then
    bashunit::skip "this user can read every file"
    return
  fi

  assert_same "returned 1" "$(
    set -e
    bashunit::rerun::load || echo "returned $?"
  )"
}

function test_persist_shows_why_a_cache_cannot_be_read() {
  local cache="$BASHUNIT_RERUN_CACHE_DIR/last-failed"
  mkdir -p "$BASHUNIT_RERUN_CACHE_DIR"
  printf 'a_test.sh:test_old\n' >"$cache"
  chmod 000 "$cache"
  if [ -r "$cache" ]; then
    bashunit::skip "this user can read every file"
    return
  fi

  assert_contains "$cache" "$(bashunit::rerun::persist 2>&1)"
}
