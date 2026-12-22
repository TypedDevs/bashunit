#!/usr/bin/env bash
set -euo pipefail

# `--list` / `--dry-run` answer "which tests would run" without running them.
# Every selection mechanism (--filter, --tag, --shard, --random-order, ...) is
# otherwise only observable by executing the suite (#1007).
#
# The fixtures deliberately do not end in *test.sh — anything that does under
# tests/ is picked up by the real suite — so every run below passes explicit
# file paths rather than the fixture directory.

LIST_BASHUNIT="$PWD/bashunit"
FIXTURES_PATH="./tests/acceptance/fixtures/list"
ALPHA="$FIXTURES_PATH/alpha.sh"
BETA="$FIXTURES_PATH/beta.sh"
TAGGED="$FIXTURES_PATH/tagged.sh"
ORDER="$FIXTURES_PATH/order.sh"
MULTITAG="$FIXTURES_PATH/multitag.sh"

# Several tests check different parts of the same `--list "$ALPHA"` run.
function set_up_before_script() {
  local stderr_file
  stderr_file="$(bashunit::temp_file)"
  ALPHA_LIST_EXIT=0
  ALPHA_LIST="$(./bashunit --list "$ALPHA" 2>"$stderr_file")" || ALPHA_LIST_EXIT=$?
  ALPHA_LIST_STDERR="$(cat "$stderr_file")"
}

function test_list_prints_every_test_as_file_and_function() {
  assert_same "\
$ALPHA::test_alpha_one
$ALPHA::test_alpha_two" "$ALPHA_LIST"
}

function test_list_exits_zero() {
  assert_successful_code "" "" "$ALPHA_LIST_EXIT"
}

function test_list_reports_the_count_on_stderr() {
  assert_same "2 tests" "$ALPHA_LIST_STDERR"
}

# A query, not a run: an empty selection is not an error the way "No tests
# found" is for a real run.
function test_list_exits_zero_and_prints_nothing_for_an_empty_selection() {
  local output
  output="$(./bashunit --list --filter "no_such_test_anywhere" "$ALPHA" "$BETA" 2>/dev/null)"

  assert_empty "$output"
}

function test_an_empty_selection_still_exits_zero() {
  local exit_code=0
  ./bashunit --list --filter "no_such_test_anywhere" "$ALPHA" >/dev/null 2>&1 || exit_code=$?

  assert_equals 0 "$exit_code"
}

function test_dry_run_is_an_alias_of_list() {
  local dry
  dry="$(./bashunit --dry-run "$ALPHA" 2>/dev/null)"

  # Without this both sides are empty when the flag is unknown, and the
  # comparison passes while proving nothing.
  assert_not_empty "$dry"
  assert_same "$ALPHA_LIST" "$dry"
}

function test_list_respects_the_filter() {
  local output
  output="$(./bashunit --list --filter "alpha_two" "$ALPHA" "$BETA" 2>/dev/null)"

  assert_same "$ALPHA::test_alpha_two" "$output"
}

function test_list_respects_tag_filtering() {
  local output
  output="$(./bashunit --list --tag slow "$TAGGED" 2>/dev/null)"

  assert_same "$TAGGED::test_tagged_slow" "$output"
}

function test_list_respects_exclude_tag_filtering() {
  local output
  output="$(./bashunit --list --exclude-tag slow "$TAGGED" 2>/dev/null)"

  assert_same "$TAGGED::test_tagged_fast" "$output"
}

# Sharding is the case the issue called out: checking balance used to need one
# full run per shard.
function test_list_shards_cover_every_test_exactly_once() {
  local all shard1 shard2 combined
  all="$(./bashunit --list "$ALPHA" "$BETA" 2>/dev/null | sort)"
  shard1="$(./bashunit --list --shard 1/2 "$ALPHA" "$BETA" 2>/dev/null)"
  shard2="$(./bashunit --list --shard 2/2 "$ALPHA" "$BETA" 2>/dev/null)"
  combined="$(printf '%s\n%s\n' "$shard1" "$shard2" | grep -v '^$' | sort)"

  # Two empty sides also compare equal; require the union to be the real suite.
  assert_not_empty "$all"
  assert_same "$all" "$combined"
}

# The ordering a seed produces must be the ordering that seed actually runs,
# or --list cannot reproduce a random-order failure.
function test_list_matches_the_execution_order_for_a_seed() {
  local dir log listed executed
  dir="$(bashunit::temp_dir)"
  log="$dir/order.log"

  # The fixture records its own execution order, so this compares orders rather
  # than parsing rendered result lines — those carry ANSI codes and a multi-byte
  # status glyph whose width depends on the locale.
  listed="$(./bashunit --list --random-order --seed 42 "$ORDER" 2>/dev/null | sed 's|.*::||')"
  LIST_ORDER_LOG="$log" ./bashunit --no-parallel --random-order --seed 42 "$ORDER" >/dev/null 2>&1
  executed="$(cat "$log")"

  assert_not_empty "$listed"
  assert_same "$listed" "$executed"
}

# Paired with the test above: if the seed did not actually reorder anything,
# comparing list order to run order would hold trivially.
function test_a_seed_actually_changes_the_listed_order() {
  local natural seeded
  natural="$(./bashunit --list "$ORDER" 2>/dev/null)"
  seeded="$(./bashunit --list --random-order --seed 42 "$ORDER" 2>/dev/null)"

  assert_not_equals "$natural" "$seeded"
}

function test_list_runs_no_test_body_and_no_script_hook() {
  local marker="$FIXTURES_PATH/.marker"
  rm -f "$marker"

  local output
  output="$(./bashunit --list "$FIXTURES_PATH/side_effect.sh" 2>/dev/null)"

  # The listing must have actually happened, or "no marker" only means the
  # command failed before reaching the fixture.
  assert_same "$FIXTURES_PATH/side_effect.sh::test_writes_a_marker" "$output"
  assert_file_not_exists "$marker"
}

function test_list_writes_no_report_file() {
  local dir report output
  dir="$(bashunit::temp_dir)"
  report="$dir/report.tap"

  output="$(./bashunit --list --report-tap "$report" "$ALPHA" 2>/dev/null)"

  assert_not_empty "$output"
  assert_file_not_exists "$report"
}

# A listing dispatches no worker, so --parallel must not aggregate the empty
# per-script dirs it left behind: that printed "No tests found" in the middle of
# the ids, which a `--list | while read` consumer would take for a test id.
function test_list_prints_the_same_ids_under_parallel() {
  local sequential parallel
  sequential="$(./bashunit --no-parallel --list "$ALPHA" 2>&1)"
  parallel="$(./bashunit --parallel --list "$ALPHA" 2>&1)"

  assert_same "$sequential" "$parallel"
  assert_not_contains "No tests found" "$parallel"
}

function test_list_format_json_emits_valid_json_with_the_documented_fields() {
  if ! command -v jq >/dev/null 2>&1; then
    bashunit::skip "jq is required to validate the JSON shape" && return
  fi

  local output
  output="$(./bashunit --list --list-format json "$ALPHA" 2>/dev/null)"

  assert_same "2" "$(printf '%s' "$output" | jq -r '.count')"
  assert_same "$ALPHA" "$(printf '%s' "$output" | jq -r '.tests[0].file')"
  assert_same "test_alpha_one" "$(printf '%s' "$output" | jq -r '.tests[0].function')"
  assert_same "Alpha one" "$(printf '%s' "$output" | jq -r '.tests[0].name')"
  assert_not_empty "$(printf '%s' "$output" | jq -r '.tests[0].line')"
}

function test_list_format_json_reports_tags() {
  if ! command -v jq >/dev/null 2>&1; then
    bashunit::skip "jq is required to validate the JSON shape" && return
  fi

  local output
  output="$(./bashunit --list --list-format json --tag slow "$TAGGED" 2>/dev/null)"

  assert_same "slow" "$(printf '%s' "$output" | jq -r '.tests[0].tags[0]')"
}

# The JSON emitter used to split the tag list on whitespace while every other
# consumer splits it on commas, so a test with two tags rendered as the single
# element "slow,fileTag" and the documented jq recipe matched nothing.
function test_list_format_json_reports_each_tag_as_its_own_element() {
  if ! command -v jq >/dev/null 2>&1; then
    bashunit::skip "jq is required to validate the JSON shape" && return
  fi

  local output
  output="$(./bashunit --list --list-format json "$MULTITAG" 2>/dev/null)"

  assert_same "2" "$(printf '%s' "$output" | jq -r '.tests[0].tags | length')"
  assert_same "slow" "$(printf '%s' "$output" | jq -r '.tests[0].tags[0]')"
  assert_same "fileTag" "$(printf '%s' "$output" | jq -r '.tests[0].tags[1]')"
}

# A tag may contain spaces (`# @tag needs a db`), so it must survive as one
# element rather than being split into three.
function test_list_format_json_keeps_a_tag_containing_spaces_intact() {
  if ! command -v jq >/dev/null 2>&1; then
    bashunit::skip "jq is required to validate the JSON shape" && return
  fi

  local output
  output="$(./bashunit --list --list-format json "$MULTITAG" 2>/dev/null)"

  assert_same "needs a db" "$(printf '%s' "$output" | jq -r '.tests[1].tags[0]')"
}

function test_list_format_json_is_valid_for_an_empty_selection() {
  if ! command -v jq >/dev/null 2>&1; then
    bashunit::skip "jq is required to validate the JSON shape" && return
  fi

  local output
  output="$(./bashunit --list --list-format json --filter "no_such_test" "$ALPHA" 2>/dev/null)"

  assert_same "0" "$(printf '%s' "$output" | jq -r '.count')"
  assert_same "0" "$(printf '%s' "$output" | jq -r '.tests | length')"
}

function test_an_unsupported_list_format_is_rejected() {
  local output
  output="$(./bashunit --list --list-format yaml "$ALPHA" 2>&1)" || true

  assert_contains "yaml" "$output"
}

function test_an_unsupported_list_format_exits_non_zero() {
  local exit_code=0
  ./bashunit --list --list-format yaml "$ALPHA" >/dev/null 2>&1 || exit_code=$?

  # Paired with the supported-value case: an unknown *flag* would also exit 1,
  # so on its own this proves nothing.
  local ok_code=0
  ./bashunit --list --list-format text "$ALPHA" >/dev/null 2>&1 || ok_code=$?

  assert_equals 1 "$exit_code"
  assert_equals 0 "$ok_code"
}

# A data provider expands to N executions but is one test function; listing it
# once keeps the output a stable identifier list.
function test_a_data_provider_test_is_listed_once() {
  local output
  output="$(./bashunit --list "$FIXTURES_PATH/provider.sh" 2>/dev/null)"

  assert_same "$FIXTURES_PATH/provider.sh::test_provided" "$output"
}

function test_json_discovery_exposes_runnable_function_ids() {
  if ! command -v jq >/dev/null 2>&1; then bashunit::skip "jq required"; return; fi
  local output
  output="$(./bashunit --list --list-format json "$ALPHA")"
  assert_same "$ALPHA::test_alpha_one" "$(printf '%s' "$output" | jq -r '.tests[0].id')"
}

function test_test_id_encoding_keeps_paths_literal_and_escapes_percent_first() {
  bashunit::helper::test_id_to_slot "a.sh::test_prefix" "test_login"
  assert_same "a.sh::test_prefix::test_login" "$_BASHUNIT_HELPER_TEST_ID_OUT"
  bashunit::helper::test_id_to_slot "a.sh" "test_prefix::test_login"
  assert_same "a.sh::test_prefix%3A%3Atest_login" "$_BASHUNIT_HELPER_TEST_ID_OUT"
  bashunit::helper::test_id_to_slot "a%3A.sh" "test_literal%3A"
  assert_same "a%3A.sh::test_literal%253A" "$_BASHUNIT_HELPER_TEST_ID_OUT"
}

function test_list_output_json_uses_the_discovery_document() {
  local expected output errors
  errors=$(bashunit::temp_file)
  expected=$(./bashunit --list --list-format json "$ALPHA")
  output=$(BASHUNIT_LIST_FORMAT=text ./bashunit --list --output json "$ALPHA" 2>"$errors")
  assert_same "$expected" "$output"
  assert_empty "$(cat "$errors")"
  output=$(./bashunit --output json --dry-run --filter no_such_test "$ALPHA" 2>"$errors")
  assert_same '{"count":0,"tests":[]}' "$output"
  output=$(./bashunit --output json --list-format json --list "$ALPHA")
  assert_same "$expected" "$output"
  output=$(BASHUNIT_OUTPUT_FORMAT=json ./bashunit --list --list-format text "$ALPHA" 2>/dev/null)
  assert_same "$ALPHA_LIST" "$output"
  output=$(BASHUNIT_LIST_FORMAT=json ./bashunit --list --output text "$ALPHA" 2>/dev/null)
  assert_same "$ALPHA_LIST" "$output"
}

function test_list_output_rejects_conflicting_explicit_formats_in_either_order() {
  local errors output code=0
  errors=$(bashunit::temp_file)
  output=$(./bashunit --list --output json --list-format text "$ALPHA" 2>"$errors") || code=$?
  assert_same 1 "$code"
  assert_empty "$output"
  assert_contains '--list-format' "$(cat "$errors")"
  code=0
  output=$(./bashunit --dry-run --list-format json --output text "$ALPHA" 2>"$errors") || code=$?
  assert_same 1 "$code"
  assert_empty "$output"
  assert_contains '--output' "$(cat "$errors")"
}

# Lists a readable file next to one with a syntax error, into STDOUT, STDERR and
# STATUS.
function _list_with_a_broken_file() {
  local dir="$1"
  shift
  printf '# @tag slow\nfunction %s() { assert_same 1 1; }\n' test_listed >"$dir/good.sh"
  printf 'function %s( {\n' test_broken >"$dir/broken.sh"

  STATUS=0
  STDOUT="$(./bashunit --skip-env-file --no-color "$@" "$dir/broken.sh" "$dir/good.sh" 2>"$dir/stderr")" || STATUS=$?
  STDERR="$(cat "$dir/stderr")"
}

function provide_list_modes() {
  bashunit::data_set --no-parallel
  bashunit::data_set --parallel
}

# @data_provider provide_list_modes
function test_list_reports_a_broken_file_on_stderr_and_fails() {
  local dir
  dir="$(bashunit::temp_dir)"

  _list_with_a_broken_file "$dir" "$1" --list

  assert_same 1 "$STATUS"
  assert_same "$dir/good.sh::test_listed" "$STDOUT"
  assert_contains "cannot load '$dir/broken.sh'" "$STDERR"
  # The message of Bash itself, in any language.
  assert_contains "$dir/broken.sh: " "$STDERR"
}

function test_json_list_reports_a_broken_file_on_stderr_and_fails() {
  local dir
  dir="$(bashunit::temp_dir)"

  _list_with_a_broken_file "$dir" --list --output json

  assert_same 1 "$STATUS"
  assert_contains '{"count":1,"tests":[{' "$STDOUT"
  assert_not_contains "broken.sh" "$STDOUT"
  assert_contains "cannot load '$dir/broken.sh'" "$STDERR"
}

function test_list_tags_reports_a_broken_file_on_stderr_and_fails() {
  local dir
  dir="$(bashunit::temp_dir)"

  _list_with_a_broken_file "$dir" --list-tags

  assert_same 1 "$STATUS"
  assert_same slow "$STDOUT"
  assert_contains "cannot load '$dir/broken.sh'" "$STDERR"
}

# Listing loads the files, so their own output must not mix with the ids.
function test_list_keeps_what_a_file_prints_while_loading_out_of_stdout() {
  local dir output
  dir="$(bashunit::temp_dir)"
  printf 'echo "loading fixtures"\nfunction %s() { assert_same 1 1; }\n' test_talkative >"$dir/loud.sh"

  output="$(./bashunit --skip-env-file --list "$dir/loud.sh" 2>"$dir/stderr")"

  assert_same "$dir/loud.sh::test_talkative" "$output"
  assert_contains "loading fixtures" "$(cat "$dir/stderr")"
}

# A test file can use any descriptor and any stream while it loads.
function test_list_survives_a_file_that_changes_its_descriptors() {
  local dir output
  dir="$(bashunit::temp_dir)"
  printf 'exec 3>&- 4>&- 5>&-\nexec 6>"%s/log"\nfunction %s() { assert_same 1 1; }\n' "$dir" test_closing >"$dir/a.sh"
  printf 'function %s() { assert_same 1 1; }\n' test_next >"$dir/b.sh"

  output="$(./bashunit --skip-env-file --list "$dir/a.sh" "$dir/b.sh" 2>/dev/null)"

  assert_same "$dir/a.sh::test_closing"$'\n'"$dir/b.sh::test_next" "$output"
  assert_empty "$(cat "$dir/log")"
}

# The process holds what the file had as stdout and stderr. A caller that reads
# the list must not wait for it.
function test_list_does_not_wait_for_a_process_that_a_file_starts() {
  local dir output
  dir="$(bashunit::temp_dir)"
  printf 'sleep 60 &\necho $! >"%s/pid"\nfunction %s() { assert_same 1 1; }\n' "$dir" test_serving >"$dir/a.sh"

  output="$(./bashunit --skip-env-file --list "$dir/a.sh" 2>&1)"

  assert_contains "$dir/a.sh::test_serving" "$output"
  assert_successful_code "$(kill "$(cat "$dir/pid")")"
}

function test_list_keeps_notices_and_settings_out_of_stdout() {
  local dir
  dir="$(bashunit::temp_dir)"
  printf 'function %s() { assert_same 1 1; }\n' test_plain >"$dir/a.sh"

  assert_same "$dir/a.sh::test_plain" \
    "$(./bashunit --skip-env-file --list --verbose "$dir/a.sh" 2>/dev/null)"

  local document
  document="$(cd "$dir" && "$LIST_BASHUNIT" --skip-env-file --list --list-format json --rerun-failed a.sh 2>/dev/null)"
  assert_same '{"count":1' "${document%%,*}"
}

# The second call runs with the descriptors 3 to 9 in use, which moves the streams
# that the error has to find again.
function test_list_reports_a_file_that_calls_exit_with_what_it_printed() {
  local dir errors status
  dir="$(bashunit::temp_dir)"
  printf 'echo "printed first"\nexit 3\n' >"$dir/leaving.sh"

  status=0
  errors="$(./bashunit --skip-env-file --no-color --list "$dir/leaving.sh" 2>&1 >/dev/null)" || status=$?
  assert_same 3 "$status"
  assert_contains "the run stopped while loading '$dir/leaving.sh'" "$errors"
  assert_contains "printed first" "$errors"

  status=0
  errors="$(./bashunit --skip-env-file --no-color --list "$dir/leaving.sh" 2>&1 >/dev/null \
    3</dev/null 4</dev/null 5</dev/null 6</dev/null 7</dev/null 8</dev/null 9</dev/null)" || status=$?
  assert_same 3 "$status"
  assert_contains "the run stopped while loading '$dir/leaving.sh'" "$errors"
}
