#!/usr/bin/env bash
set -euo pipefail

# @data_provider provide_words
function test_closest_finds_the_name_that_was_meant() {
  local expected=$1 word=$2
  shift 2

  assert_same "$expected" "$(printf '%s\n' "$@" | bashunit::suggest::closest "$word")"
}

function provide_words() {
  # A typo, with more changes in longer names.
  bashunit::data_set assert_equals assert_equal assert_empty assert_equals assert_same
  bashunit::data_set --parallel --paralel --profile --parallel -p
  bashunit::data_set tests tsets src tests docs
  bashunit::data_set bench bnech test bench doc
  bashunit::data_set Makefile makefile README Makefile
  bashunit::data_set assert_directory_exists assert_direcotry_exist assert_file_exists assert_directory_exists
  bashunit::data_set --parallel --parralel --profile --parallel
  bashunit::data_set assert_equals asert_equals assert_empty assert_equals
  bashunit::data_set "" tset docs tests
  bashunit::data_set "" assert_exists assert_exec assert_exit_code
  # A word that is missing or short.
  bashunit::data_set --report-html --html --coverage-report-html --report-html --report-md
  bashunit::data_set deploy_the_app deploy_app deploy deploy_the_app
  bashunit::data_set assert_equals assert_eq assert_equals assert_exec assert_equals_all
  bashunit::data_set --coverage --cov --coverage-min --coverage --config-file
  bashunit::data_set --random-order --random --seed --random-order
  bashunit::data_set "" --report --report-html --report-md --coverage-report
  bashunit::data_set assert_matches assert_match assert_match_snapshot assert_match_named_snapshot assert_matches
  bashunit::data_set assert_exit_code assert_exit assert_exec assert_exit_code
  # A word too much.
  bashunit::data_set assert_contains assert_text_contains assert_contains assert_text
  # The opposite is never meant.
  bashunit::data_set "" --file --skip-env-file
  bashunit::data_set "" --tag-of --exclude-tag
  bashunit::data_set assert_have_been_called assert_called assert_not_called assert_have_been_called
  bashunit::data_set "" assert_not_ready assert_ready
  bashunit::data_set "" user_can_never_log_in user_can_log_in
  # Nothing alike.
  bashunit::data_set "" _run provide_runs run_tests
  bashunit::data_set "" kubectl jq docker helm
  bashunit::data_set "" -x -f -s
  bashunit::data_set "" word
}

# A suite can have thousands of tests with names like this.
function test_closest_is_fast_for_many_names() {
  local names
  names="$(bashunit::temp_file)"
  "$AWK" 'BEGIN { for (i = 1000; i < 4000; i++) print "order_" i "_of_a_customer_with_a_cart" }' >"$names"
  echo order_9999_of_a_customer_with_a_cart >>"$names"

  measure_cpu _write_closest order_9999_of_a_customer_with_a_crat "$names"

  assert_same order_9999_of_a_customer_with_a_cart "$CLOSEST"
  # One second with the awk of Alpine, and 25 when each name is compared to its end.
  assert_less_than 10 "$CPU_SECONDS"
}

function _write_closest() {
  CLOSEST="$(bashunit::suggest::closest "$1" <"$2")"
}

function test_closest_takes_the_first_of_two_that_are_as_close() {
  assert_same "abcd1" "$(printf '%s\n' abcd1 abcd2 | bashunit::suggest::closest abcd3)"
}

function deploy_the_app() {
  :
}

# @data_provider provide_functions
function test_closest_function() {
  assert_same "$2" "$(bashunit::suggest::closest_function "$1")"
}

function provide_functions() {
  bashunit::data_set assert_equal assert_equals
  bashunit::data_set assertEquals assert_equals
  bashunit::data_set assertFileExists assert_file_exists
  bashunit::data_set assert_dir_exists assert_directory_exists
  bashunit::data_set assert_match assert_matches
  bashunit::data_set assert_success assert_successful_code
  bashunit::data_set assert_called assert_have_been_called
  bashunit::data_set spy bashunit::spy
  bashunit::data_set temp_file bashunit::temp_file
  bashunit::data_set temp_fiel bashunit::temp_file
  bashunit::data_set bashunit::data_sets bashunit::data_set
  bashunit::data_set bashunit::assert_same assert_same
  bashunit::data_set deploy_app deploy_the_app
  bashunit::data_set deplo_the_app deploy_the_app
  # From other frameworks.
  bashunit::data_set assert assert_true
  bashunit::data_set assert_output assert_same
  bashunit::data_set assert_line assert_contains
  bashunit::data_set assert_failure assert_unsuccessful_code
  bashunit::data_set assert_regex assert_matches
  bashunit::data_set assert_gt assert_greater_than
  bashunit::data_set bashunit:mock bashunit::mock
  bashunit::data_set refute_output assert_not_contains
  bashunit::data_set assertNull assert_empty
  bashunit::data_set assert_is_empty assert_empty
  bashunit::data_set assert_is_not_empty assert_not_empty
  bashunit::data_set stub bashunit::mock
}

function test_a_missing_program_is_not_taken_for_a_function() {
  local name suggestions
  # In a subshell, for functions that many projects have.
  suggestions=$(
    for name in main start stop status clean build setup die warn login notify install config deploy \
      run_app check_env print_usage; do
      eval "function $name() { :; }"
    done
    for name in awk base64 buildah bzip2 clang cmake code composer convert curl date diff docker \
      ffmpeg file gcloud gzip helm hexdump ifconfig join jq kubectl lsof mail make maven mocha mypy \
      netlify nginx node objdump openssl pnpm podman psql python3 redis-cli ruby rustc sftp shellcheck \
      sort stat stern sudo tail terraform tmux tree vault vite wget xmllint yarn zstd docker-compose \
      aws_completer pg_dump mysql_config apt-get; do
      bashunit::suggest::closest_function "$name" | sed "s/^/$name: /"
    done
  )

  assert_empty "$suggestions"
}
