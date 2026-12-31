# bash completion for bashunit                            -*- shell-script -*-
#
# Install (bash-completion):
#   cp completions/bashunit.bash /usr/local/etc/bash_completion.d/bashunit
# or source it from your ~/.bashrc:
#   source /path/to/bashunit/completions/bashunit.bash
#
# The test-flag list between the GENERATED markers comes from tools/cli-flags.tsv:
# edit the table and run tools/generate-cli.sh. tests/unit/main/completions_test.sh
# checks the rest against src/main/test.sh and src/main/subcommands.sh.
# Works on bash 3.0+ (plain compgen -W, no bash-completion helpers required).

_BASHUNIT_COMPLETIONS_SUBCOMMANDS="test bench doc init upgrade assert watch"

# Flags accepted by the doc subcommand.
_BASHUNIT_COMPLETIONS_DOC_OPTS="--custom -e --env --boot -h --help"

# Flags accepted by the assert subcommand, in front of the assertion.
_BASHUNIT_COMPLETIONS_ASSERT_OPTS="-e --env --boot -h --help"

# BEGIN GENERATED test flags (tools/generate-cli.sh)
_BASHUNIT_COMPLETIONS_TEST_OPTS="--boot --changed --coverage --coverage-diff \
--coverage-exclude --coverage-min --coverage-paths --coverage-report \
--coverage-report-cobertura --coverage-report-html --debug --detailed --dry-run --env \
--exclude-filter --exclude-tag --fail-on-flaky --fail-on-risky --failures-only --filter \
--gha-annotations --help --id --jobs --list --list-format --list-suites --list-tags \
--log-gha --log-junit --login --no-color --no-coverage-report --no-output \
--no-output-on-failure --no-parallel --no-progress --no-snapshot-create --order-by --output \
--parallel --pass-with-no-tests --profile --random-order --repeat --report-html \
--report-json --report-junit --report-md --report-tap --rerun-failed --retry --run-all \
--sandbox --sandbox-allow --seed --shard --show-incomplete --show-output --show-skipped \
--simple --skip-env-file --snapshot-prune --snapshot-report-unused --snapshot-update \
--stop-on-failure --strict --suite --tag --test-timeout --verbose --watch -R -S -e -f -h -j \
-l -p -r -s -u -vvv -w"
# END GENERATED test flags

_BASHUNIT_COMPLETIONS_ASSERT_FNS="assert_array_contains assert_array_length \
assert_array_not_contains assert_arrays_equal assert_assertion_fails \
assert_assertion_fails_with assert_assertion_passes assert_between assert_command_available assert_command_not_found \
assert_contains assert_contains_ignore_case assert_date_after \
assert_date_before assert_date_equals assert_date_within_delta \
assert_date_within_range assert_directory_exists assert_directory_not_exists \
assert_duration assert_duration_greater_than assert_duration_less_than \
assert_empty assert_equals assert_exec assert_exit_code assert_false \
assert_file_contains assert_file_exists assert_file_not_contains \
assert_file_not_exists assert_file_permissions assert_files_equals \
assert_files_not_equals assert_general_error assert_greater_or_equal_than \
assert_greater_than assert_is_directory assert_is_directory_empty \
assert_is_directory_not_empty assert_is_directory_not_readable \
assert_is_directory_not_writable assert_is_directory_readable \
assert_is_directory_writable assert_is_file assert_is_file_empty assert_is_file_executable \
assert_is_file_not_empty assert_is_file_not_executable assert_is_file_not_readable \
assert_is_file_not_writable assert_is_file_readable assert_is_file_writable \
assert_is_not_symlink assert_is_symlink \
assert_json_contains assert_json_equals assert_json_key_exists assert_json_key_not_exists assert_json_length \
assert_less_or_equal_than assert_less_than assert_line_count \
assert_match_named_snapshot assert_match_named_snapshot_ignore_colors \
assert_match_snapshot assert_match_snapshot_ignore_colors assert_matches \
assert_not_between assert_not_contains assert_not_empty assert_not_equals assert_not_matches \
assert_not_same assert_same assert_string_ends_with \
assert_string_matches_format assert_string_not_ends_with \
assert_string_not_matches_format assert_string_not_starts_with \
assert_string_starts_with assert_successful_code assert_symlink_to assert_true \
assert_unsuccessful_code assert_within_delta"

# compgen output is split into COMPREPLY words on purpose; mapfile/read -a would need bash 4+.
# shellcheck disable=SC2207
_bashunit_completions() {
  local cur prev
  COMPREPLY=()
  cur="${COMP_WORDS[COMP_CWORD]}"
  prev="${COMP_WORDS[COMP_CWORD - 1]}"

  # Value hints for options that take an argument.
  case "$prev" in
  --output)
    COMPREPLY=($(compgen -W "text tap json junit" -- "$cur"))
    return 0
    ;;
  -j | --jobs)
    COMPREPLY=($(compgen -W "auto" -- "$cur"))
    return 0
    ;;
  -e | --env | --boot)
    COMPREPLY=($(compgen -f -- "$cur"))
    return 0
    ;;
  --list-format)
    COMPREPLY=($(compgen -W "text json" -- "$cur"))
    return 0
    ;;
  --order-by)
    COMPREPLY=($(compgen -W "defined defects random" -- "$cur"))
    return 0
    ;;
  --gha-annotations)
    COMPREPLY=($(compgen -W "auto always never" -- "$cur"))
    return 0
    ;;
  -f | --filter | --id | --exclude-filter | --sandbox-allow | --suite | --tag | --exclude-tag | --repeat | --retry | --seed | --shard | --test-timeout)
    return 0
    ;;
  esac

  # `bashunit assert <fn>` completes the public assertion names.
  if [ "$COMP_CWORD" -ge 2 ] && [ "${COMP_WORDS[1]}" = "assert" ]; then
    case "$cur" in
    -*) COMPREPLY=($(compgen -W "$_BASHUNIT_COMPLETIONS_ASSERT_OPTS" -- "$cur")) ;;
    *) COMPREPLY=($(compgen -W "$_BASHUNIT_COMPLETIONS_ASSERT_FNS" -- "$cur")) ;;
    esac
    return 0
  fi

  # `bashunit doc <filter>` completes assertion names, plus its own flags.
  if [ "$COMP_CWORD" -ge 2 ] && [ "${COMP_WORDS[1]}" = "doc" ]; then
    case "$cur" in
    -*) COMPREPLY=($(compgen -W "$_BASHUNIT_COMPLETIONS_DOC_OPTS" -- "$cur")) ;;
    *) COMPREPLY=($(compgen -W "$_BASHUNIT_COMPLETIONS_ASSERT_FNS" -- "$cur")) ;;
    esac
    return 0
  fi

  # First word: subcommands (plus flags, since `test` is the default command).
  if [ "$COMP_CWORD" -eq 1 ] && [ "${cur#-}" = "$cur" ]; then
    # Also offer test files/dirs, as `bashunit tests/` is the common shorthand.
    # One assignment: Bash 3.0 cannot parse an array append.
    COMPREPLY=($(compgen -W "$_BASHUNIT_COMPLETIONS_SUBCOMMANDS" -- "$cur") $(compgen -f -- "$cur"))
    return 0
  fi

  case "$cur" in
  -*)
    COMPREPLY=($(compgen -W "$_BASHUNIT_COMPLETIONS_TEST_OPTS" -- "$cur"))
    ;;
  *)
    COMPREPLY=($(compgen -f -- "$cur"))
    ;;
  esac
  return 0
}

complete -o filenames -F _bashunit_completions bashunit 2>/dev/null || true
