#!/usr/bin/env bash
set -euo pipefail

function test_tap_output_passing_tests_matches_snapshot() {
  local test_file=tests/acceptance/fixtures/test_bashunit_when_a_test_passes.sh

  assert_match_snapshot "$(run_bashunit --no-parallel --output tap "$test_file")"
}

function test_tap_output_failing_tests_matches_snapshot() {
  local test_file=tests/acceptance/fixtures/test_bashunit_when_a_test_fail.sh

  assert_match_snapshot "$(run_bashunit --no-parallel --output tap "$test_file" 2>&1 || true)"
}

function test_tap_output_env_var_equivalent_to_flag() {
  local test_file=tests/acceptance/fixtures/test_bashunit_when_a_test_passes.sh
  local via_flag
  local via_env

  via_flag=$(run_bashunit --no-parallel --output tap "$test_file")
  via_env=$(BASHUNIT_OUTPUT_FORMAT=tap run_bashunit --no-parallel "$test_file")

  assert_equals "$via_flag" "$via_env"
}

function test_tap_output_exits_non_zero_on_failure() {
  local test_file=tests/acceptance/fixtures/test_bashunit_when_a_test_fail.sh

  assert_general_error "$(run_bashunit --no-parallel --output tap "$test_file" 2>&1)"
}

# TAP 13 reads an unescaped `#` on a test line as the start of a directive, so a
# title holding one hands the consumer a directive bashunit never meant. The
# dangerous direction is a FAILING test titled "... # SKIP ...": every consumer
# reads `not ok` with a SKIP directive as not-a-failure, and the failure leaves
# CI silently.
#
# `--report-tap` has escaped this since #1119; the `--output tap` stream, which
# a different emitter writes, never did.
function test_output_tap_escapes_a_hash_in_the_description() {
  local dir
  dir="$(bashunit::temp_dir tap_hash)"
  {
    printf 'function test_titled() {\n'
    printf '  bashunit::set_test_title "validates input # SKIP unsupported"\n'
    printf '  assert_same "expected" "actual"\n'
    printf '}\n'
  } >"$dir/hash_test.sh"

  local output
  output=$(run_bashunit --no-parallel --no-color \
    --output tap "$dir/hash_test.sh" 2>/dev/null) || true

  local line
  line=$(printf '%s\n' "$output" | grep -E '^not ok' | head -1)

  assert_contains '\#' "$line"
  assert_not_contains ' # SKIP' "$line"
}

function test_output_tap_keeps_a_number_at_the_end_of_a_name() {
  local dir output
  dir="$(bashunit::temp_dir)"
  printf '%s\n' 'function test_http_404() { assert_same 1 1; }' 'function test_case_2() { :; }' \
    'function test_later_3() { bashunit::skip "until    version 5"; }' 'function test_red_4() { assert_same 1 2; }' \
    'function test_plan_5() { bashunit::todo "in    May"; }' \
    >"$dir/number_test.sh"

  output="$(BASHUNIT_SHOW_EXECUTION_TIME=true ./bashunit --skip-env-file --output tap \
    "$dir/number_test.sh" 2>&1)" || true

  assert_contains $'\nok 1 - Http 404\n' "$output"
  assert_contains $'\nok 2 - Case 2 # SKIP risky (no assertions)\n' "$output"
  assert_contains $'\nok 3 - Later 3 # SKIP until    version 5\n' "$output"
  assert_contains $'\nnot ok 4 - Red 4\n' "$output"
  assert_contains $'\nok 5 - Plan 5 # TODO in    May\n' "$output"
}

# The workers numbered their tests from 1, the plan was "1..0", and the lines of two
# failures mixed.
function test_output_tap_of_a_parallel_run_is_one_valid_report() {
  local dir output status=0
  dir="$(bashunit::temp_dir)"
  printf '%s\n' 'function test_green() { assert_same 1 1; }' 'function test_red_one() { assert_same 1 2; }' \
    'function test_left_out() { bashunit::skip "needs jq"; }' >"$dir/first_test.sh"
  printf '%s\n' 'function test_red_two() { assert_same 3 4; }' 'function test_planned() { bashunit::todo "in May"; }' \
    'function tear_down_after_script() { false; }' >"$dir/second_test.sh"

  output="$(run_bashunit --parallel --jobs 4 --output tap "$dir" 2>/dev/null)" || status=$?

  assert_same 1 "$status"
  assert_same $'TAP version 13\n1..6' "$(printf '%s\n' "$output" | head -2)"
  assert_same "1 2 3 4 5 6 " \
    "$(printf '%s\n' "$output" | sed -n -e 's/^ok \([0-9]*\) .*/\1/p' -e 's/^not ok \([0-9]*\) .*/\1/p' | tr '\n' ' ')"
  assert_matches "ok [0-9] - Green" "$output"
  assert_matches "not ok [0-9] - Red one" "$output"
  assert_matches "ok [0-9] - Left out # SKIP needs jq" "$output"
  assert_matches "ok [0-9] - Planned # TODO in May" "$output"
  assert_matches "not ok [0-9] - Tear down after script" "$output"
}

# The lines came from the texts that a test prints, not from its result: a test that failed
# after a bashunit::skip was "ok", and one with a failed assertion and an error was there
# twice.
# @data_provider provide_tap_options
function test_output_tap_has_one_line_for_the_result_of_each_test() {
  local dir stream report
  dir="$(bashunit::temp_dir)"
  _write_tests_with_several_results "$dir"

  stream="$(run_bashunit --no-parallel --output tap "$@" "$dir" 2>/dev/null)" || true
  report="$(run_bashunit --parallel --output tap "$@" "$dir" 2>/dev/null)" || true

  assert_contains "ok 1 - Fine" "$stream"
  assert_contains "not ok Skip and fail" "$(_tap_results "$stream")"
  assert_same "$(_tap_results "$report")" "$(_tap_results "$stream")"
  assert_same "$(_tap_count "$stream")" "$(printf '%s\n' "$stream" | sed -n 's/^1\.\.//p')"
}

function provide_tap_options() {
  bashunit::data_set --run-all
  bashunit::data_set --run-all --failures-only
  bashunit::data_set --run-all --repeat 2
  bashunit::data_set --run-all --retry 1
  bashunit::data_set --run-all --strict
  bashunit::data_set --run-all --simple
  bashunit::data_set --run-all --fail-on-risky
}

function _write_tests_with_several_results() {
  cat >"$1/results_test.sh" <<'EOF'
function test_fine() { echo "ok 9 - not a result"; assert_same 1 1; }
function test_skip_and_fail() { bashunit::skip "why"; assert_same 1 2; }
function test_todo_and_error() { bashunit::todo "what"; command_that_does_not_exist; }
function test_fail_and_error() { assert_same 1 2; command_that_does_not_exist; }
function test_two_failures() { assert_same 1 2; assert_same 3 4 "with a label"; }
function test_two_skips() { bashunit::skip "why"; bashunit::skip "and why"; }
function test_odd_bytes() { bashunit::skip $'caf\351'; }
function test_no_assertion() { echo "nothing"; }
# @data_provider provide_numbers
function test_number() { assert_same 1 "$1"; }
function provide_numbers() { bashunit::data_set 1; bashunit::data_set 2; }
function tear_down_after_script() { return 3; }
EOF
}

# The results without their numbers, because in a parallel run, the order differs.
function _tap_results() {
  printf '%s\n' "$1" | sed -n -e 's/^ok [0-9]* - /ok /p' -e 's/^not ok [0-9]* - /not ok /p' | LC_ALL=C sort
}

function _tap_count() {
  _tap_results "$1" | wc -l | tr -d ' '
}

# prove stops at the first block that its reader does not know, and misses all tests behind.
function test_the_reader_of_perl_reads_every_result() {
  if ! perl -MTAP::Parser -e 1 >/dev/null 2>&1; then
    bashunit::skip "needs Perl with TAP::Parser" && return
  fi
  local dir output mode
  dir="$(bashunit::temp_dir)"
  _write_tests_with_several_results "$dir"
  printf '%s\n' 'function test_blank_line() { printf "a\n\n  b\n"; assert_same "x: y" "- z"; }' \
    'function test_indented() { printf "  a\nb\\\\n \"c\"\n"; assert_same 1 2; }' >"$dir/texts_test.sh"

  for mode in --no-parallel --parallel; do
    # The run ends with 1, and strict mode would stop there.
    output="$({ run_bashunit "$mode" --output tap --run-all "$dir" 2>/dev/null || true; } | perl -MTAP::Parser -e '
      my $parser = TAP::Parser->new({ tap => join "", <STDIN> });
      my $tests = 0;
      while (my $line = $parser->next) {
        $tests++ if $line->is_test;
        next unless $line->is_yaml;
        print $line->data->{output} if ($line->data->{output} // "") =~ /b/;
        print "no message\n" unless length $line->data->{message};
      }
      print "$tests tests, planned: ", $parser->tests_planned, ", errors: ", join(" ", $parser->parse_errors), "\n";
    ')"

    assert_contains $'a\n\n  b\n' "$output"
    assert_contains $'  a\nb\\n "c"' "$output"
    assert_contains "13 tests, planned: 13, errors: " "$output"
    assert_not_contains "no message" "$output"
  done
}

# @data_provider provide_documents
function test_what_a_file_prints_while_it_loads_is_not_in_the_document() {
  local dir mode output text
  dir="$(bashunit::temp_dir)"
  printf '%s\n' 'echo "starts to load"' 'function test_loaded() { assert_same 1 1; }' >"$dir/loud_test.sh"
  printf 'echo "boots"\n' >"$dir/bootstrap.sh"
  printf 'echo "has settings"\n' >"$dir/settings.sh"

  for mode in --no-parallel --parallel; do
    output="$(BASHUNIT_BOOTSTRAP="$dir/bootstrap.sh" ./bashunit --skip-env-file "$mode" \
      --boot "$dir/settings.sh" --output "$1" "$dir" 2>"$dir/errors")"

    assert_string_starts_with "$2" "$output"
    for text in "starts to load" "boots" "has settings"; do
      assert_not_contains "$text" "$output"
      assert_file_contains "$dir/errors" "$text"
    done
  done
}

# @data_provider provide_documents
function test_what_other_options_print_is_not_in_the_document() {
  local root=$PWD dir mode output
  dir="$(bashunit::temp_dir)"
  printf 'function test_options() { assert_same 1 1; }\n' >"$dir/a_test.sh"

  for mode in --no-parallel --parallel; do
    output="$(cd "$dir" && "$root/bashunit" --skip-env-file "$mode" --verbose --snapshot-report-unused \
      --output "$1" a_test.sh 2>/dev/null)"

    assert_string_starts_with "$2" "$output"
    assert_not_contains "Filter:" "$output"
    assert_not_contains "unused snapshots" "$output"
    assert_string_starts_with "$2" "$(cd "$dir" && "$root/bashunit" --skip-env-file "$mode" --rerun-failed \
      --output "$1" a_test.sh 2>/dev/null)"
  done
}

function provide_documents() {
  bashunit::data_set json "{"
  bashunit::data_set junit "<?xml"
  bashunit::data_set tap "TAP version 13"
}

# @data_provider provide_formats
function test_the_exit_code_is_the_same_in_every_format() {
  local dir mode
  dir="$(bashunit::temp_dir)"
  # Fails in every first attempt.
  printf 'function test_flaky() { if [ -f "%s" ]; then rm "%s"; else : >"%s"; fi; assert_file_not_exists "%s"; }\n' \
    "$dir/seen" "$dir/seen" "$dir/seen" "$dir/seen" >"$dir/flaky_test.sh"

  for mode in --no-parallel --parallel; do
    _exit_code_of 1 "$mode" --output "$1" --filter nothing "$dir"
    _exit_code_of 0 "$mode" --output "$1" --filter nothing --pass-with-no-tests "$dir"
    _exit_code_of 0 "$mode" --output "$1" --retry 1 "$dir"
    _exit_code_of 1 "$mode" --output "$1" --retry 1 --fail-on-flaky "$dir"
  done
}

function provide_formats() {
  bashunit::data_set text
  bashunit::data_set tap
  bashunit::data_set json
  bashunit::data_set junit
}

function _exit_code_of() {
  local expected=$1 status=0
  shift
  run_bashunit "$@" >/dev/null 2>&1 || status=$?
  assert_same "$expected" "$status" "bashunit $*"
}
