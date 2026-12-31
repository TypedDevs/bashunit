#!/usr/bin/env bash
# shellcheck disable=SC2317

# The completion scripts have to know the options of src/main/, the subcommands of the entry
# point and the public assertions.

BASH_COMPLETION_FILE="completions/bashunit.bash"
ZSH_COMPLETION_FILE="completions/_bashunit"

# The options of cmd_test, from its parser. `--suite` and `--list-suites` are read before it, in
# apply_suites. An option with an optional value also has the form `--name=*`.
function completions_expected_test_flags() {
  {
    awk '/^function bashunit::main::parse_test_([[:alpha:]_]+_option|options)\(\)/,/^}$/' src/main/test.sh
    awk '/^function bashunit::main::apply_suites\(\)/,/^}$/' src/main/test.sh
  } |
    sed 's/ | --[a-z-]*=\*//' |
    grep -E '^[[:space:]]+--?[a-zA-Z][a-zA-Z0-9-]*( \| --?[a-zA-Z][a-zA-Z0-9-]*)*\)' |
    sed 's/)$//' | tr -d ' ' | tr '|' '\n' |
    LC_ALL=C sort -u
}

# The options of cmd_doc. The zsh script has one list for both.
function completions_expected_doc_flags() {
  awk '/^function bashunit::main::cmd_doc\(\)/,/^}$/' src/main/subcommands.sh |
    grep -E '^[[:space:]]+--?[a-zA-Z][a-zA-Z0-9-]*( \| --?[a-zA-Z][a-zA-Z0-9-]*)*\)' |
    sed 's/)$//' | tr -d ' ' | tr '|' '\n' |
    LC_ALL=C sort -u
}

function completions_expected_assert_functions() {
  grep -hoE '^function assert_[a-z_0-9]+' src/assert/*.sh |
    sed 's/^function //' | LC_ALL=C sort -u
}

function completions_bash_flags() {
  (
    # shellcheck source=/dev/null
    source "$BASH_COMPLETION_FILE" 2>/dev/null
    echo "$_BASHUNIT_COMPLETIONS_TEST_OPTS" | tr ' ' '\n' | grep -v '^$' | LC_ALL=C sort -u
  )
}

# The options of the zsh script. Each one is there twice, as in
# '(-p --parallel)'{-p,--parallel}'[...]'. Only the second place offers it, so the first one is
# left out.
function completions_zsh_flags() {
  # Each punctuation char maps to a space (char-by-char); the repeated spaces are intentional.
  # shellcheck disable=SC2020
  sed '/local -a/d; s/\[[^]]*\]//g; s/(\([^)]*\))//g' "$ZSH_COMPLETION_FILE" |
    tr '{}(),"'"'"':' '      ' | tr ' \t' '\n\n' |
    grep -E '^--?[a-zA-Z][a-zA-Z0-9-]*$' |
    LC_ALL=C sort -u
}

function test_bash_completion_script_exists_and_passes_syntax_check() {
  assert_file_exists "$BASH_COMPLETION_FILE"
  assert_successful_code "$(bash -n "$BASH_COMPLETION_FILE" 2>&1)"
}

function test_zsh_completion_script_exists_and_passes_syntax_check() {
  assert_file_exists "$ZSH_COMPLETION_FILE"
  if ! command -v zsh >/dev/null 2>&1; then
    bashunit::skip "zsh not available" && return
  fi
  assert_successful_code "$(zsh -n "$ZSH_COMPLETION_FILE" 2>&1)"
}

function test_bash_completion_flags_match_main_sh() {
  local expected actual
  expected=$(completions_expected_test_flags)
  actual=$(completions_bash_flags)

  assert_same "$expected" "$actual"
}

function test_zsh_completion_flags_match_main_sh() {
  local expected actual
  expected=$(
    {
      completions_expected_test_flags
      completions_expected_doc_flags
    } | LC_ALL=C sort -u
  )
  actual=$(completions_zsh_flags)

  assert_same "$expected" "$actual"
}

function test_bash_completion_doc_flags_match_main_sh() {
  local expected actual
  expected=$(completions_expected_doc_flags)
  actual=$(
    # shellcheck source=/dev/null
    source "$BASH_COMPLETION_FILE" 2>/dev/null
    echo "$_BASHUNIT_COMPLETIONS_DOC_OPTS" | tr ' ' '\n' | grep -v '^$' | LC_ALL=C sort -u
  )

  assert_same "$expected" "$actual"
}

function test_bash_completion_assert_flags_match_main_sh() {
  local expected actual
  expected=$(awk '/^function bashunit::main::cmd_assert\(\)/,/^}$/' src/main/assert.sh |
    sed 's/ | --[a-z-]*=\*//g' |
    grep -E '^[[:space:]]+--?[a-z][a-z-]*( \| --?[a-z][a-z-]*)*\)' |
    sed 's/)$//' | tr -d ' ' | tr '|' '\n' | LC_ALL=C sort -u)
  actual=$(
    # shellcheck source=/dev/null
    source "$BASH_COMPLETION_FILE" 2>/dev/null
    echo "$_BASHUNIT_COMPLETIONS_ASSERT_OPTS" | tr ' ' '\n' | grep -v '^$' | LC_ALL=C sort -u
  )

  assert_contains "--env" "$expected"
  assert_same "$expected" "$actual"
}

function test_bash_completion_lists_all_subcommands() {
  local subcommands
  subcommands=$(
    # shellcheck source=/dev/null
    source "$BASH_COMPLETION_FILE" 2>/dev/null
    echo "$_BASHUNIT_COMPLETIONS_SUBCOMMANDS"
  )

  local sub
  for sub in test bench doc init upgrade assert watch; do
    assert_contains "$sub" "$subcommands"
  done
}

function test_zsh_completion_lists_all_subcommands() {
  local content
  content=$(cat "$ZSH_COMPLETION_FILE")

  local sub
  for sub in test bench doc init upgrade assert watch; do
    assert_contains "$sub" "$content"
  done
}

function test_bash_completion_assert_functions_match_src() {
  local expected actual
  expected=$(completions_expected_assert_functions)
  actual=$(
    # shellcheck source=/dev/null
    source "$BASH_COMPLETION_FILE" 2>/dev/null
    echo "$_BASHUNIT_COMPLETIONS_ASSERT_FNS" | tr ' ' '\n' | grep -v '^$' | LC_ALL=C sort -u
  )

  assert_same "$expected" "$actual"
}

# The names in the table that the scripts are made from.
function completions_table_flags() {
  awk -F '\t' '!/^#/ && NF { print $2 }' tools/cli-flags.tsv | tr ' ' '\n' | grep -v '^$' |
    LC_ALL=C sort -u
}

function test_flag_table_matches_main_sh() {
  local expected actual
  expected=$(completions_expected_test_flags)
  actual=$(completions_table_flags)

  assert_not_empty "$actual"
  assert_same "$expected" "$actual"
}

function test_generated_completions_are_up_to_date() {
  local output
  local ec=0
  output=$("$BASH" tools/generate-cli.sh --check 2>&1) || ec=$?

  assert_same "" "$output"
  assert_successful_code "" "" "$ec"
}

function test_generator_check_names_the_stale_file_after_a_table_edit() {
  local copy
  copy=$(bashunit::temp_dir)
  mkdir -p "$copy/tools" "$copy/completions" "$copy/src/console" "$copy/docs"
  cp tools/generate-cli.sh "$copy/tools/"
  cp src/console/header.sh "$copy/src/console/"
  cp docs/command-line.md "$copy/docs/"
  cp completions/bashunit.bash completions/_bashunit "$copy/completions/"
  sed 's/Run tests sequentially/Run the tests one at a time/' tools/cli-flags.tsv >"$copy/tools/cli-flags.tsv"

  local output
  local ec=0
  output=$("$BASH" "$copy/tools/generate-cli.sh" --check 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_contains "Out of date: completions/_bashunit" "$output"
  assert_contains "Out of date: src/console/header.sh" "$output"
  assert_contains "Out of date: docs/command-line.md" "$output"
  assert_not_contains "completions/bashunit.bash" "$output"
}

function test_generator_escapes_quotes_brackets_and_backslashes_for_zsh() {
  local copy
  copy=$(bashunit::temp_dir)
  mkdir -p "$copy/tools" "$copy/completions" "$copy/src/console" "$copy/docs"
  cp tools/generate-cli.sh "$copy/tools/"
  cp src/console/header.sh "$copy/src/console/"
  cp docs/command-line.md "$copy/docs/"
  cp completions/bashunit.bash completions/_bashunit "$copy/completions/"
  printf '%s\t%s\t%s\t%s\t%s\t%s' "Execution" "--probe" "-" "-" "Don't [x] a\\b" "-" >"$copy/tools/cli-flags.tsv"

  "$BASH" "$copy/tools/generate-cli.sh" >/dev/null

  assert_file_contains "$copy/completions/_bashunit" "'--probe[Don'\\''t \\[x\\] a\\\\b]'"
  if command -v zsh >/dev/null 2>&1; then
    {
      sed -n '/BEGIN GENERATED/,/END GENERATED/p' "$copy/completions/_bashunit"
      # shellcheck disable=SC2016 # zsh expands it, not this shell
      printf '%s\n' 'print -r -- "${test_flag_specs[1]}"'
    } >"$copy/probe.zsh"
    assert_same "--probe[Don't \\[x\\] a\\\\b]" "$(zsh "$copy/probe.zsh")"
  fi
}

function test_generated_help_keeps_literal_shell_characters() {
  local copy
  copy=$(bashunit::temp_dir)
  mkdir -p "$copy/tools" "$copy/completions" "$copy/src/console" "$copy/docs"
  cp tools/generate-cli.sh "$copy/tools/"
  cp src/console/header.sh "$copy/src/console/"
  cp docs/command-line.md "$copy/docs/"
  cp completions/bashunit.bash completions/_bashunit "$copy/completions/"
  local description="Don't [x] a\\b"
  # shellcheck disable=SC2016
  local continuation='Keep $GITHUB_STEP_SUMMARY literal'
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' \
    "Execution" "--probe" "-" "-" "$description" "$continuation" >"$copy/tools/cli-flags.tsv"

  "$BASH" "$copy/tools/generate-cli.sh" >/dev/null

  local output
  output=$(
    # shellcheck source=/dev/null
    source "$copy/src/console/header.sh"
    bashunit::console_header::print_test_options
  )
  local expected
  expected=$(printf 'Options:\n\nExecution:\n  %-29s%s\n                              %s' \
    "--probe" "$description" "$continuation")
  assert_same "$expected" "$output"
}

function test_generated_docs_escape_pipes_and_keep_docs_only_markdown() {
  local copy
  copy=$(bashunit::temp_dir)
  mkdir -p "$copy/tools" "$copy/completions" "$copy/src/console" "$copy/docs"
  cp tools/generate-cli.sh "$copy/tools/"
  cp src/console/header.sh "$copy/src/console/"
  cp docs/command-line.md "$copy/docs/"
  cp completions/bashunit.bash completions/_bashunit "$copy/completions/"
  local docs_description='Use [`example`](https://example.test/) | alternative'
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
    "Execution" "--probe" "<N|auto>" "-" "Shared description" "-" "$docs_description" >"$copy/tools/cli-flags.tsv"

  "$BASH" "$copy/tools/generate-cli.sh" >/dev/null

  assert_file_contains "$copy/docs/command-line.md" \
    '| `--probe <N\|auto>` | Use [`example`](https://example.test/) \| alternative |'
  assert_file_not_contains "$copy/src/console/header.sh" "https://example.test/"
  assert_file_not_contains "$copy/completions/_bashunit" "https://example.test/"
}

function test_a_docs_only_description_edit_marks_only_the_docs_stale() {
  local copy
  copy=$(bashunit::temp_dir)
  mkdir -p "$copy/tools" "$copy/completions" "$copy/src/console" "$copy/docs"
  cp tools/generate-cli.sh "$copy/tools/"
  cp src/console/header.sh "$copy/src/console/"
  cp docs/command-line.md "$copy/docs/"
  cp completions/bashunit.bash completions/_bashunit "$copy/completions/"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
    "Execution" "--probe" "-" "-" "Shared description" "-" "First docs description" >"$copy/tools/cli-flags.tsv"
  "$BASH" "$copy/tools/generate-cli.sh" >/dev/null
  sed 's/First docs description/Second docs description/' "$copy/tools/cli-flags.tsv" >"$copy/flags.tsv"
  mv "$copy/flags.tsv" "$copy/tools/cli-flags.tsv"

  local output ec=0
  output=$("$BASH" "$copy/tools/generate-cli.sh" --check 2>&1) || ec=$?

  assert_general_error "" "" "$ec"
  assert_same "Out of date: docs/command-line.md (run tools/generate-cli.sh)" "$output"
}
