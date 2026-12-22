#!/usr/bin/env bash

function bashunit::console_header::print_version_with_env() {
  local filter=${1:-}
  shift || true

  if ! bashunit::env::is_show_header_enabled; then
    return
  fi

  bashunit::console_header::print_version "$filter" "$@"

  if bashunit::env::is_dev_mode_enabled; then
    printf "%sDev log:%s %s\n" \
      "${_BASHUNIT_COLOR_INCOMPLETE}" "${_BASHUNIT_COLOR_DEFAULT}" "$BASHUNIT_DEV_LOG"
  fi
}

##
# Prints the seed used to randomize test order, so a failing run can be replayed
# with `--seed <n>`.
##
function bashunit::console_header::print_random_order_seed() {
  local seed=$1
  printf "%sRandomized with seed:%s %s\n" \
    "${_BASHUNIT_COLOR_INCOMPLETE}" "${_BASHUNIT_COLOR_DEFAULT}" "$seed"
}

function bashunit::console_header::print_version() {
  local filter=${1:-}
  shift || true

  # Bash 3.0 compatible: check argument count after shift
  local files_count=$#
  local total_tests
  if [ "$files_count" -eq 0 ]; then
    total_tests=0
  elif bashunit::parallel::is_enabled && bashunit::env::is_simple_output_enabled; then
    # Skip counting in parallel+simple mode for faster startup
    total_tests=0
  else
    # Read via the return slot, not $(...): the capture subshell would discard
    # the provider-map cache find_total_tests builds per file, forcing the
    # runner to re-scan each file with a second awk fork.
    bashunit::helper::find_total_tests "$filter" "$@" >/dev/null
    total_tests=$_BASHUNIT_HELPER_TOTAL_TESTS_OUT
  fi

  if bashunit::env::is_header_ascii_art_enabled; then
    cat <<EOF
_               _                   _
| |__   __ _ ___| |__  __ __ ____ (_) |_
| '_ \ / _' / __| '_ \| | | | '_ \| | __|
| |_) | (_| \__ \ | | | |_| | | | | | |_
|_.__/ \__,_|___/_| |_|\___/|_| |_|_|\__|
EOF
    if [ "$total_tests" -eq 0 ]; then
      printf "%s\n" "$BASHUNIT_VERSION"
    else
      printf "%s | Tests: %s\n" "$BASHUNIT_VERSION" "$total_tests"
    fi
    return
  fi

  if [ "$total_tests" -eq 0 ]; then
    printf "%s%sbashunit%s - %s\n" \
      "$_BASHUNIT_COLOR_BOLD" "$_BASHUNIT_COLOR_PASSED" "$_BASHUNIT_COLOR_DEFAULT" "$BASHUNIT_VERSION"
  else
    printf "%s%sbashunit%s - %s | Tests: %s\n" \
      "${_BASHUNIT_COLOR_BOLD}" "${_BASHUNIT_COLOR_PASSED}" "${_BASHUNIT_COLOR_DEFAULT}" \
      "$BASHUNIT_VERSION" "$total_tests"
  fi
}

function bashunit::console_header::print_help() {
  cat <<EOF
Usage: bashunit <command> [arguments] [options]

Commands:
  test [path]         Run tests (default command)
  bench [path]        Run benchmarks
  assert <fn> <args>  Run standalone assertion
  doc [filter]        Display assertion documentation
  init [dir]          Initialize a new test directory
  watch [path]        Watch files and re-run tests on change
  upgrade             Upgrade bashunit to latest version

Global Options:
  -h, --help        Show this help message
  -v, --version     Display the current version

Run 'bashunit <command> --help' for command-specific options.

Examples:
  bashunit test tests/                Run all tests in directory
  bashunit tests/                     Run all tests (shorthand)
  bashunit bench                      Run all benchmarks
  bashunit assert equals "foo" "foo"  Run standalone assertion
  bashunit doc contains               Show docs for 'contains' assertions
  bashunit init                       Initialize test directory

More info: https://bashunit.com/command-line
EOF
}

function bashunit::console_header::print_test_help() {
  cat <<EOF
Usage: bashunit test [path] [options]
       bashunit [path] [options]

Run test files. Without a path, search BASHUNIT_DEFAULT_PATH.

Examples:
  Run the test at a line
    bashunit test tests/login_test.sh:12
  Preview a selection
    bashunit test --list --filter login tests/
  Replay failures from the previous run
    bashunit test --rerun-failed
  Print execution results as JSON
    bashunit test --output json tests/

Arguments:
  path                        File or directory containing tests
                              Directories run all '*test.sh' files.
                              Wildcards can match multiple files.

EOF
  bashunit::console_header::print_test_options
}

# BEGIN GENERATED test flags (tools/generate-cli.sh)
function bashunit::console_header::print_test_options() {
  printf '%s\n' 'Options:

Selection:
  --id <path::function>        Run one exact function and all its provider rows
  -f, --filter <name>          Only run matching test functions
  --exclude-filter <name>      Skip matching functions (repeatable)
  --suite <name>               Use [suite:<name>] from .bashunitrc (repeatable)
  --list-suites                Print the suites in .bashunitrc and exit
  --tag <expr>                 Match @tag expressions (repeatable, OR logic)
                              Supports '\''a&&b'\'' (AND) and '\''!a'\'' (NOT)
  --exclude-tag <name>         Skip matching @tag values (repeatable)
                              Exclusions win over inclusions.
  --rerun-failed               Replay failures saved in .bashunit/last-failed
  --changed [<ref>]            Select test files changed since <ref>
                              Default: origin/HEAD, then HEAD
  --list, --dry-run            Print selected tests without running them
  --list-format <fmt>          List as text (default) or json
                              Also accepts --list --output json
  --list-tags                  Print selected tags, one per line, then exit
  --shard <i>/<n>              Run shard i of n (split the suite across runners)

Execution:
  -p, --parallel               Run tests in parallel (unlimited concurrency)
  -j, --jobs <N|auto>          Run up to N parallel jobs (auto = CPU cores)
  --no-parallel                Run tests sequentially
  -R, --run-all                Run all assertions after a failure
  -S, --stop-on-failure        Stop on the first failure
  --pass-with-no-tests         Exit 0 when the run selects no tests
  --test-timeout <seconds>     Fail tests taking longer than N seconds (0 = off)
  --retry <n>                  Retry failed tests up to N times (0 = off)
  --repeat <n>                 Run each test N times, failing if any run fails
  --order-by <mode>            Order by defined (default), defects or random
                              Defects puts the previous run'\''s failures first.
  --random-order               Randomize test execution order
  --seed <n>                   Set a reproducible random-order seed
  --strict                     Enable strict shell mode (set -euo pipefail)
  --sandbox                    Fail unmocked external commands
  --sandbox-allow <cmd,...>    Allow commands in the sandbox (repeatable)
  --fail-on-risky              Fail tests that have no assertions
  --fail-on-flaky              Fail tests that pass only after a retry
  -w, --watch                  Watch for changes and re-run tests

Output and reports:
  --output <format>            Stdout format: text (default), tap, json or junit
  -s, --simple                 Show dots
  --detailed                   Show detailed output (default)
  --failures-only              Only show failures
  --show-skipped               Show the skipped tests summary
  --show-incomplete            Show the incomplete tests summary
  --show-output                Show test output on failure (default: enabled)
  --no-output-on-failure       Hide test output on failure
  --no-progress                Hide real-time progress, show final results
  --no-output                  Suppress all output
  --no-color                   Disable colors (honors NO_COLOR)
  -vvv, --verbose              Show execution details
  --debug [file]               Enable shell debug mode
  --profile                    Show the slowest tests
                              Count: BASHUNIT_PROFILE_COUNT (default: 10)
  --log-junit, --report-junit <file>
                              Write a JUnit XML report
  --log-gha <file>             Write GitHub Actions annotations to a file
  --gha-annotations <mode>     Annotate stdout: auto, always or never
                              Auto enables annotations in GitHub Actions.
  -r, --report-html <file>     Write an HTML report
  --report-tap <file>          Write a TAP version 13 report
  --report-json <file>         Write a JSON report
  --report-md <file>           Write a Markdown summary
                              Auto-appends to $GITHUB_STEP_SUMMARY.

Snapshots:
  -u, --snapshot-update        Rewrite snapshots (combine with --filter)
  --no-snapshot-create         Fail on missing snapshots (for CI)
  --snapshot-report-unused     List unused snapshots (requires a full run)
  --snapshot-prune             Delete unused snapshots (requires a full run)

Coverage:
  --coverage                   Enable code coverage tracking
  --coverage-paths <paths>     Source paths to track (default: auto-discover)
  --coverage-exclude <pats>    Patterns to exclude (comma-separated)
  --coverage-report [file]     Write LCOV (default: coverage/lcov.info)
  --coverage-report-html [dir] Write HTML (default: coverage/html)
  --coverage-report-cobertura [file]
                              Write Cobertura XML for GitLab/Azure/Jenkins
                              Default: coverage/cobertura.xml
  --coverage-min <pct>         Fail if coverage is below this percentage
  --coverage-diff <ref>        Report coverage of lines changed since ref
  --no-coverage-report         Disable file output, report to the console

Environment and help:
  -e, --env, --boot <file>     Load an env/bootstrap file (supports arguments)
  --skip-env-file              Ignore the settings in .env and .bashunitrc
  -l, --login                  Run tests in a login shell
  -h, --help                   Show this help message

Deprecated:
  -a, --assert <fn> <args>     Run a standalone assertion
                              deprecated: use '\''bashunit assert'\'''
}
# END GENERATED test flags

function bashunit::console_header::print_bench_help() {
  cat <<EOF
Usage: bashunit bench [path] [options]

Run benchmark files. Searches for '*bench.sh' files.

Arguments:
  path                        File or directory containing benchmarks

Options:
  -e, --env, --boot <file>    Load a custom env/bootstrap file (supports args)
  -f, --filter <name>         Only run benchmarks matching the name
  --baseline <file>           Compare against a previous --report-json result
  --baseline-tolerance <pct>  Allowed regression before failing (default: 10)
  --baseline-update <file>    Write this run as the new baseline
  --report-json <file>        Write machine-readable benchmark results
  --report-junit <file>       Write JUnit XML benchmark results
  -s, --simple                Simple output
  --detailed                  Detailed output (default)
  -vvv, --verbose             Show execution details
  --skip-env-file             Ignore the settings in .env and .bashunitrc
  -l, --login                 Run in login shell context
  --no-color                  Disable colored output (honors NO_COLOR env var)
  -h, --help                  Show this help message

Examples:
  bashunit bench
  bashunit bench benchmarks/
  bashunit bench --filter "parse"
  bashunit bench --report-json bench.json
  bashunit bench --baseline bench.json --baseline-tolerance 5
EOF
}

function bashunit::console_header::print_doc_help() {
  cat <<EOF
Usage: bashunit doc [options] [filter]

Display documentation for assertion functions.

Arguments:
filter                      Optional filter to show only matching assertions

Options:
--custom                    Show only the assertions your project defines
-e, --env, --boot <file>    Load a bootstrap file defining custom assertions

Examples:
bashunit doc                Show all assertions
bashunit doc equals         Show assertions containing 'equals'
bashunit doc file           Show file-related assertions
bashunit doc --custom       Show only your project's own assertions
EOF
}

function bashunit::console_header::print_init_help() {
  cat <<EOF
Usage: bashunit init [directory]

Initialize a new test directory with sample files.

Arguments:
  directory                   Target directory (default: tests)

Creates:
  - bootstrap.sh              Setup file for test configuration
  - example_test.sh           Sample test file to get started
  - .github/workflows/tests.yml  CI workflow using the official action

Examples:
  bashunit init               Create tests/ directory
  bashunit init spec          Create spec/ directory
EOF
}


function bashunit::console_header::print_upgrade_help() {
  cat <<EOF
Usage: bashunit upgrade

Upgrade bashunit to the latest version.

Downloads and installs the newest release from GitHub.
EOF
}

function bashunit::console_header::print_assert_help() {
  cat <<EOF
Usage: bashunit assert <function> [args...]
  bashunit assert "<command>" <assertion1> <arg1> [<assertion2> <arg2>...]

Run standalone assertion(s) without creating a test file.

Single assertion:
  bashunit assert equals "foo" "foo"
  bashunit assert same "1" "1"
  bashunit assert contains "world" "hello world"
  bashunit assert exit_code 0 "echo 'success'"

Multiple assertions on command output:
  bashunit assert "echo 'error' && exit 1" exit_code "1" contains "error"
  bashunit assert "./my_script.sh" exit_code "0" contains "success" not_contains "error"

Arguments:
  function                    Assertion function name (with or without 'assert_' prefix)
  command                     Command to execute (for multi-assertion mode)
  assertion                   Assertion name (exit_code, contains, equals, etc.)
  arg                         Expected value for the assertion

Note: You can also use 'bashunit test --assert <fn> <args>' (deprecated).
  The 'bashunit assert' subcommand is the recommended approach.

More info: https://bashunit.com/standalone
EOF
}

function bashunit::console_header::print_watch_help() {
  cat << 'ENDOFHELP'
Usage: bashunit watch [path...] [test-options]

Watch .sh files for changes and automatically re-run tests.

Arguments:
  [path...]       Directories or files to watch and test (default: .)
                  A src/ directory is watched as well.

Options:
  -h, --help      Show this help message
  Any option accepted by 'bashunit test' is also accepted here.

Requirements:
  Linux:  inotifywait  (sudo apt install inotify-tools)
  macOS:  fswatch      (brew install fswatch)

Examples:
  bashunit watch                      Watch current directory
  bashunit watch tests/               Watch the tests/ and src/ directories
  bashunit watch a_test.sh::test_one  Re-run one test when its file changes
  bashunit watch tests/ --filter user Watch and filter by name
  bashunit watch tests/ --simple      Watch with simple output
ENDOFHELP
}
