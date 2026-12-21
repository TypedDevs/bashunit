#!/usr/bin/env bash
# Writes the `bashunit test` flag lists that are generated from tools/cli-flags.tsv.
# Usage: tools/generate-cli.sh [--check]
#   --check  write nothing; exit 1 and name every file that is out of date
set -eu
# Bash 3.0 reports a failing command as a success while pipefail is on.
case "${BASH_VERSION:-}" in
3.0*) set +o pipefail ;;
*) set -o pipefail ;;
esac

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FLAGS_FILE="$ROOT_DIR/tools/cli-flags.tsv"
BASH_COMPLETION="$ROOT_DIR/completions/bashunit.bash"
ZSH_COMPLETION="$ROOT_DIR/completions/_bashunit"
TEST_HELP="$ROOT_DIR/src/console/header.sh"
TEST_DOC="$ROOT_DIR/docs/command-line.md"
BEGIN_MARKER="# BEGIN GENERATED test flags (tools/generate-cli.sh)"
END_MARKER="# END GENERATED test flags"
# A Windows checkout can turn LF into CRLF; the table and scripts are compared
# without it so --check does not report every file as stale there.
CARRIAGE_RETURN=$(printf '\r')

# Reads the table into parallel arrays. `-` marks an empty field: with a tab
# IFS, `read` merges consecutive tabs, so a truly empty field shifts the columns.
function generate_cli::load_flags() {
  FLAG_COUNT=0
  local group names value action description more docs
  while IFS=$'\t' read -r group names value action description more docs || [ -n "$group" ]; do
    case "$group" in '' | '#'*) continue ;; esac
    if [ -z "$description" ] || [ -z "$more" ]; then
      echo "tools/cli-flags.tsv: expected 6 tab-separated columns in the row for: $names" >&2
      exit 1
    fi
    [ "$value" = "-" ] && value=""
    [ "$action" = "-" ] && action=""
    more=${more%"$CARRIAGE_RETURN"}
    [ "$more" = "-" ] && more=""
    docs=${docs%"$CARRIAGE_RETURN"}
    [ "$docs" = "-" ] && docs=""
    FLAG_NAMES[FLAG_COUNT]=$names
    FLAG_GROUPS[FLAG_COUNT]=$group
    FLAG_VALUES[FLAG_COUNT]=$value
    FLAG_ACTIONS[FLAG_COUNT]=$action
    FLAG_DESCRIPTIONS[FLAG_COUNT]=$description
    FLAG_CONTINUATIONS[FLAG_COUNT]=$more
    FLAG_DOC_DESCRIPTIONS[FLAG_COUNT]=$docs
    FLAG_COUNT=$((FLAG_COUNT + 1))
  done <"$FLAGS_FILE"
}

function generate_cli::bash_region() {
  local words="" i name
  for ((i = 0; i < FLAG_COUNT; i++)); do
    for name in ${FLAG_NAMES[i]}; do
      words="$words$name"$'\n'
    done
  done

  local sorted
  sorted=$(printf '%s' "$words" | LC_ALL=C sort -u)

  local out="" line="_BASHUNIT_COMPLETIONS_TEST_OPTS=\""
  local line_start=true
  for name in $sorted; do
    if [ "$line_start" = false ] && [ $((${#line} + ${#name})) -gt 90 ]; then
      out="$out$line \\"$'\n'
      line=""
      line_start=true
    fi
    if [ "$line_start" = true ]; then line="$line$name"; else line="$line $name"; fi
    line_start=false
  done
  printf '%s%s"\n' "$out" "$line"
}

# sed, not ${var//pat/rep}: how a replacement treats backslashes changed in Bash 4.3.
function generate_cli::zsh_escape() {
  ZSH_ESCAPED=$(printf '%s\n' "$1" | sed -e 's/\\/\\\\/g' -e "s/'/'\\\\''/g" -e 's/\[/\\[/g' -e 's/\]/\\]/g')
}

function generate_cli::zsh_region() {
  local i names spec group_list brace_list name
  echo "  local -a test_flag_specs"
  echo "  test_flag_specs=("
  for ((i = 0; i < FLAG_COUNT; i++)); do
    names=${FLAG_NAMES[i]}
    generate_cli::zsh_escape "${FLAG_DESCRIPTIONS[i]}"
    case "$names" in
      *' '*)
        group_list=$names
        brace_list=""
        for name in $names; do
          if [ -z "$brace_list" ]; then brace_list=$name; else brace_list="$brace_list,$name"; fi
        done
        spec="'($group_list)'{$brace_list}'[$ZSH_ESCAPED]${FLAG_ACTIONS[i]}'"
        ;;
      *)
        spec="'${names}[$ZSH_ESCAPED]${FLAG_ACTIONS[i]}'"
        ;;
    esac
    echo "    $spec"
  done
  echo "  )"
}

function generate_cli::flag_label() {
  local i=$1 name
  FLAG_LABEL=""
  for name in ${FLAG_NAMES[i]}; do
    if [ -z "$FLAG_LABEL" ]; then FLAG_LABEL=$name; else FLAG_LABEL="$FLAG_LABEL, $name"; fi
  done
  if [ -n "${FLAG_VALUES[i]}" ]; then FLAG_LABEL="$FLAG_LABEL ${FLAG_VALUES[i]}"; fi
}

function generate_cli::help_text() {
  local i label group=""
  printf 'Options:\n'
  for ((i = 0; i < FLAG_COUNT; i++)); do
    if [ "${FLAG_GROUPS[i]}" != "$group" ]; then
      group=${FLAG_GROUPS[i]}
      printf '\n%s:\n' "$group"
    fi
    generate_cli::flag_label "$i"
    label=$FLAG_LABEL
    if [ "${#label}" -gt 29 ]; then
      printf '  %s\n                              %s\n' "$label" "${FLAG_DESCRIPTIONS[i]}"
    else
      printf '  %-29s%s\n' "$label" "${FLAG_DESCRIPTIONS[i]}"
    fi
    if [ -n "${FLAG_CONTINUATIONS[i]}" ]; then
      printf '                              %s\n' "${FLAG_CONTINUATIONS[i]}"
    fi
  done
}

function generate_cli::help_region() {
  local options
  options=$(generate_cli::help_text)
  options=$(printf '%s' "$options" | sed "s/'/'\\\\''/g")
  printf "function bashunit::console_header::print_test_options() {\n  printf '%%s\\\\n' '%s'\n}\n" "$options"
}

function generate_cli::docs_region() {
  local i label description
  printf '| Option | Description |\n|--------|-------------|\n'
  for ((i = 0; i < FLAG_COUNT; i++)); do
    generate_cli::flag_label "$i"
    label=$(printf '%s' "$FLAG_LABEL" | sed 's/|/\\|/g')
    description=${FLAG_DOC_DESCRIPTIONS[i]}
    if [ -z "$description" ]; then
      description=${FLAG_DESCRIPTIONS[i]}
      if [ -n "${FLAG_CONTINUATIONS[i]}" ]; then
        description="$description ${FLAG_CONTINUATIONS[i]}"
      fi
    fi
    description=$(printf '%s' "$description" | sed 's/|/\\|/g')
    printf '| `%s` | %s |\n' "$label" "$description"
  done
}

# Replaces the lines between the marker comments of $1 with the contents of $2,
# writing the result to $3. The markers keep their own indentation.
function generate_cli::splice() {
  local target=$1 region=$2 out=$3
  local begin=$BEGIN_MARKER end=$END_MARKER
  if [ "$target" = "$TEST_DOC" ]; then
    begin="<!-- BEGIN GENERATED test flags -->"
    end="<!-- END GENERATED test flags -->"
  fi
  local begins ends
  begins=$(grep -cF "$begin" "$target" || true)
  ends=$(grep -cF "$end" "$target" || true)
  if [ "$begins" != 1 ] || [ "$ends" != 1 ]; then
    echo "${target#"$ROOT_DIR"/}: expected one '$begin' and one '$end' line" >&2
    exit 1
  fi
  awk -v begin="$begin" -v end="$end" -v region="$region" '
    { sub(/\r$/, "") }
    index($0, begin) { print; while ((getline line < region) > 0) print line; skipping = 1; next }
    index($0, end) { skipping = 0 }
    !skipping { print }
  ' "$target" >"$out"
}

function generate_cli::main() {
  local check=false
  case "${1:-}" in
    --check) check=true ;;
    '') ;;
    *)
      echo "Usage: tools/generate-cli.sh [--check]" >&2
      exit 2
      ;;
  esac

  generate_cli::load_flags

  GENERATE_CLI_WORK=$(mktemp -d)
  trap 'rm -rf "$GENERATE_CLI_WORK"' EXIT
  local work=$GENERATE_CLI_WORK

  generate_cli::bash_region >"$work/bash.region"
  generate_cli::zsh_region >"$work/zsh.region"
  generate_cli::help_region >"$work/help.region"
  generate_cli::docs_region >"$work/docs.region"

  local stale=0 pair target region
  for pair in "$BASH_COMPLETION:$work/bash.region" "$ZSH_COMPLETION:$work/zsh.region" \
    "$TEST_HELP:$work/help.region" "$TEST_DOC:$work/docs.region"; do
    target=${pair%%:*}
    region=${pair#*:}
    generate_cli::splice "$target" "$region" "$work/out"
    tr -d '\r' <"$target" >"$work/current"
    if ! cmp -s "$work/current" "$work/out"; then
      if [ "$check" = true ]; then
        echo "Out of date: ${target#"$ROOT_DIR"/} (run tools/generate-cli.sh)" >&2
        stale=1
      else
        cat "$work/out" >"$target"
        echo "Wrote ${target#"$ROOT_DIR"/}"
      fi
    fi
  done

  return "$stale"
}

generate_cli::main "$@"
