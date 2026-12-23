#!/usr/bin/env bash
set -euo pipefail

# The docs drifted behind the code for several releases before a full audit found
# it: 17 registered settings were missing from docs/configuration.md, 19 from
# .env.example, and two flags existed in the parser but not in --help. Reviews do
# not catch that reliably, so it is a test.
#
# The checks compare *sets of names*, never prose, so a rewording never breaks
# them. Adding a flag or a setting without documenting it does.

function set_up_before_script() {
  ENV_FILE="src/config/env.sh"
  ENV_EXAMPLE=".env.example"
  CONFIG_DOC="docs/configuration.md"
  CLI_DOC="docs/command-line.md"
}

# Every `: "${BASHUNIT_X:=...}"` line in env.sh, one name per line, sorted.
# BASHUNIT_NO_DEPRECATION_WARNINGS is a read-only opt-out consulted with `:-`
# rather than registered with a default, so it is added explicitly.
function _registered_settings() {
  {
    grep -oE '^[[:space:]]*: "\$\{BASHUNIT_[A-Z_]+' "$ENV_FILE" | sed 's/.*{//'
    echo "BASHUNIT_NO_DEPRECATION_WARNINGS"
  } | sort -u
}

function _documented_in_env_example() {
  grep -oE '^#?BASHUNIT_[A-Z_]+' "$ENV_EXAMPLE" | sed 's/^#//' | sort -u
}

function _documented_in_configuration() {
  grep -oE 'BASHUNIT_[A-Z_]+' "$CONFIG_DOC" | sort -u
}

# Each check below is a one-directional `comm`, so an extractor that stops
# matching produces an empty set and "nothing is missing" holds -- the guard
# that catches an undocumented new setting passes precisely when it has stopped
# working. Proven by mutation: pointing ENV_FILE at a missing file left both
# "is documented" tests green.
#
# The floors are deliberately far below the current counts (79 settings each),
# since these only ever grow; they exist to catch an extractor returning
# nothing or almost nothing, not to track the exact number.
function test_every_extractor_still_finds_the_names_it_parses() {
  assert_greater_than 40 "$(_registered_settings | wc -l)"
  assert_greater_than 40 "$(_documented_in_env_example | wc -l)"
  assert_greater_than 40 "$(_documented_in_configuration | wc -l)"
  assert_greater_than 20 "$(_help_flags | wc -l)"
  assert_greater_than 20 "$(_cli_doc_flags | wc -l)"
}


function test_every_registered_setting_appears_in_env_example() {
  local missing
  missing="$(comm -23 <(_registered_settings) <(_documented_in_env_example) | tr '\n' ' ')"

  assert_empty "$missing"
}

function test_env_example_lists_no_setting_that_does_not_exist() {
  local unknown
  unknown="$(comm -13 <(_registered_settings) <(_documented_in_env_example) | tr '\n' ' ')"

  assert_empty "$unknown"
}

function test_every_registered_setting_is_documented_in_configuration_md() {
  local missing
  missing="$(comm -23 <(_registered_settings) <(_documented_in_configuration) | tr '\n' ' ')"

  assert_empty "$missing"
}

# The reverse direction: a page naming a setting the code no longer registers is
# just as misleading as an undocumented one.
function test_configuration_md_documents_no_setting_that_does_not_exist() {
  local unknown
  unknown="$(comm -13 <(_registered_settings) <(_documented_in_configuration) | tr '\n' ' ')"

  assert_empty "$unknown"
}

# Long flags advertised by `bashunit test --help`.
function _help_flags() {
  ./bashunit test --help 2>&1 | grep -oE '(^|[ ,])--[a-z][a-z-]+' |
    tr -d ' ,' | sort -u
}

# Long flags the reference page mentions anywhere. Two deliberate typos live in
# the "Unknown options" example, and `--custom` belongs to the doc subcommand.
function _cli_doc_flags() {
  grep -ohE '\-\-[a-z][a-z-]+' "$CLI_DOC" | sort -u |
    grep -vxE -- '--(parralel|filterr|custom|version)'
}

function test_every_flag_in_the_help_is_documented_on_the_command_line_page() {
  local missing
  missing="$(comm -23 <(_help_flags) <(_cli_doc_flags) | tr '\n' ' ')"

  assert_empty "$missing"
}

# A documented flag that no parser branch accepts would exit non-zero with
# "unknown option" the moment a reader copied it.
function test_every_flag_on_the_command_line_page_is_accepted_by_a_parser() {
  local flag unknown=""
  while IFS= read -r flag; do
    [ -z "$flag" ] && continue
    # A branch may list alternatives: `-e | --env | --boot)`, so the flag can be
    # followed by `)` or by ` |` instead.
    if ! grep -qE -- "[[:space:]|(]$flag([[:space:]]*\||\))" \
      src/main/test.sh src/main/bench.sh src/main/subcommands.sh \
      src/cli/watch.sh bashunit; then
      unknown="$unknown $flag"
    fi
  done < <(_cli_doc_flags)

  assert_empty "$unknown"
}

# "<page>#<anchor>" for each heading of the docs, spelled as the site does it.
function _docs_anchors() {
  env LC_ALL=C awk '
    FNR == 1 { page = FILENAME; sub(/.*\//, "", page); sub(/\.md$/, "", page); fence = 0; split("", seen) }
    match($0, /^ *```+/) {
      marks = gsub(/`/, "`", $0)
      if (!fence) fence = marks; else if (marks >= fence) fence = 0
      next
    }
    fence || !/^#+ / { next }
    match($0, /\{#[^}]+\}/) { print page substr($0, RSTART + 1, RLENGTH - 2); next }
    {
      gsub(/[^A-Za-z0-9]+/, "-")
      gsub(/^-|-$/, "")
      anchor = (/^[0-9]/ ? "_" : "") tolower($0)
      print page "#" anchor (seen[anchor] ? "-" seen[anchor] : "")
      seen[anchor]++
    }
  ' docs/*.md | LC_ALL=C sort -u
}

# "<page>#<anchor>" for each link to a heading of the docs.
function _docs_links() {
  env LC_ALL=C awk '
    FNR == 1 { page = FILENAME; sub(/.*\//, "", page); sub(/\.md$/, "", page) }
    {
      rest = $0
      while (match(rest, /\]\((https:\/\/bashunit\.com)?(\/[a-z0-9-]+)?#[^) ]+[) ]/)) {
        link = substr(rest, RSTART + 2, RLENGTH - 3)
        rest = substr(rest, RSTART + RLENGTH)
        sub(/^https:\/\/bashunit\.com/, "", link)
        print (link ~ /^#/ ? page : "") (link ~ /^\// ? substr(link, 2) : link)
      }
    }
  ' docs/*.md README.md CHANGELOG.md | LC_ALL=C sort -u
}

# A link to a heading that is gone opens the top of the page, and the build of the site
# does not notice it.
function test_every_link_to_a_heading_of_the_docs_finds_it() {
  assert_greater_than 100 "$(_docs_links | wc -l)"

  assert_empty "$(LC_ALL=C comm -13 <(_docs_anchors) <(_docs_links))"
}
