#!/usr/bin/env bash

# Refuses syntax that the oldest supported Bash does not have. The job with Bash 3.0 only finds
# it when a test runs that line. Rules of style do not belong here.

# Return offending shell source lines, excluding comments and documentation.
function bashunit::compat::offenders_in() {
  find "$1" -name '*.sh' -type f -print0 |
    xargs -0 grep -nHE "$2" 2>/dev/null | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' || true
}

function test_compatibility_scan_ignores_documentation_and_checks_nested_shell_files() {
  local dir
  dir="$(bashunit::temp_dir)"
  mkdir -p "$dir/nested sources"
  printf '%s\n' 'declare -A documented' >"$dir/AGENTS.md"
  printf '%s\n' 'declare -A unsupported' >"$dir/nested sources/runtime.sh"

  local hits
  hits="$(bashunit::compat::offenders_in "$dir" 'declare -A')"

  assert_not_contains "AGENTS.md" "$hits"
  assert_contains "nested sources/runtime.sh:1:declare -A unsupported" "$hits"
}

# Every "<file>:<line>" in the then-branch of a version gate of at least $2.
#
# A gate is `if [ "$_BASHUNIT_BASH_GE_NN" = 1 ]; then` at column 0, up to the `else` or `fi` at
# column 0. An indented one is only a condition inside of other code, see
# adrs/adr-013-bash-version-gated-fast-paths.md.
function bashunit::compat::gated_lines_in() {
  find "$1" -name '*.sh' -type f -print0 |
    xargs -0 awk -v min="$2" '
      FNR == 1 { gate = 0 }
      /^if \[ "\$_BASHUNIT_BASH_GE_[0-9]+" = 1 \]; then$/ {
        tier = $0
        sub(/^.*_GE_/, "", tier)
        sub(/".*$/, "", tier)
        gate = tier + 0
        next
      }
      /^(else|fi)$/ { gate = 0; next }
      gate > 0 && gate >= min { printf "%s:%d\n", FILENAME, FNR }
    '
}

# The lines with a construct that no gate covers.
#
# $3 is the version of Bash that has it, such as 31 for `printf -v`. With 0, no gate is enough,
# because an older Bash cannot even read the file.
#
# grep does the matching, because the patterns are written for it.
function bashunit::compat::ungated_offenders_in() {
  local dir=$1
  local pattern=$2
  local min=$3

  local hits
  hits="$(bashunit::compat::offenders_in "$dir" "$pattern")"
  [ -n "$hits" ] || return 0

  if [ "$min" -eq 0 ]; then
    printf '%s\n' "$hits"
    return 0
  fi

  local allowed
  allowed=$'\n'"$(bashunit::compat::gated_lines_in "$dir" "$min")"$'\n'

  local line file lineno rest
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    file=${line%%:*}
    rest=${line#*:}
    lineno=${rest%%:*}
    case "$allowed" in
    *$'\n'"$file:$lineno"$'\n'*) continue ;;
    esac
    printf '%s\n' "$line"
  done <<EOF
$hits
EOF
}

function bashunit::compat::ungated_offenders() {
  bashunit::compat::ungated_offenders_in "src/" "$1" "$2"
}

# Where a statement can start: also behind a `;`, `then` or `do`.
function bashunit::compat::append_prefix_pattern() {
  local pattern='(^|[;&|]|\bthen\b|\bdo\b|\belse\b)[[:space:]]*'
  pattern="$pattern"'(local[[:space:]]+|declare[[:space:]]+[^[:space:]]+[[:space:]]+|export[[:space:]]+)?'
  pattern="$pattern"'[A-Za-z_][A-Za-z0-9_]*(\[[^]]*\])?\+='
  echo "$pattern"
}

# Bash 3.0 stores `local arr=(a b)` as the text "(a b)" in one element. Write it on two lines:
#
#   local arr
#   arr=(a b)
function test_src_has_no_compound_array_assignment_attached_to_local() {
  assert_empty "$(bashunit::compat::ungated_offenders \
    '^[[:space:]]*local[[:space:]]+[A-Za-z_][A-Za-z0-9_]*=\(' 32)"
}

# In `${var//#/x}`, Bash 3.0 takes the `#` for the start of the text and replaces nothing, and a
# `%` for its end. Write `${var//[#]/…}` and `${var//[%]/…}`.
function test_src_has_no_bare_hash_or_percent_substitution_pattern() {
  assert_empty "$(bashunit::compat::ungated_offenders \
    '\$\{[A-Za-z_][A-Za-z0-9_]*(\[[^]]*\])?//[#%][^a-zA-Z0-9_[]' 0)"
}

# `printf -v` is Bash 3.1+. Use a return slot, see .agnostic-ai/rules/return-slots.md.
function test_src_has_no_printf_assignment() {
  assert_empty "$(bashunit::compat::ungated_offenders 'printf[[:space:]]+(-[a-zA-Z]*v)' 31)"
}

# String `x+=y` is Bash 3.1+. Use `var="$var$more"`. `(( x += 1 ))` works on 3.0. An older Bash
# can read a file with it, unlike the one for arrays below.
function test_src_has_no_string_append_assignment() {
  local pattern
  pattern="$(bashunit::compat::append_prefix_pattern)"'([^(]|$)'

  assert_empty "$(bashunit::compat::ungated_offenders "$pattern" 31)"
}

# With `arr+=(x)`, Bash 3.0 cannot read the file at all, so no gate helps. Bash 3.2 can, so a
# run on macOS does not show it. Use `arr[${#arr[@]}]=x`.
function test_src_has_no_array_append_assignment() {
  local pattern
  pattern="$(bashunit::compat::append_prefix_pattern)"'\('

  assert_empty "$(bashunit::compat::ungated_offenders "$pattern" 0)"
}

function test_the_append_rules_each_match_only_their_own_construct() {
  local dir
  dir="$(bashunit::temp_dir)"
  printf 'function f() {\n  x+=y\n}\n' >"$dir/string_append.sh"
  printf 'function f() {\n  arr+=(x)\n}\n' >"$dir/array_append.sh"

  local string_pattern array_pattern
  string_pattern="$(bashunit::compat::append_prefix_pattern)"'([^(]|$)'
  array_pattern="$(bashunit::compat::append_prefix_pattern)"'\('

  local string_hits array_hits
  string_hits="$(bashunit::compat::offenders_in "$dir" "$string_pattern")"
  array_hits="$(bashunit::compat::offenders_in "$dir" "$array_pattern")"

  assert_contains "string_append.sh" "$string_hits"
  assert_not_contains "array_append.sh" "$string_hits"
  assert_contains "array_append.sh" "$array_hits"
  assert_not_contains "string_append.sh" "$array_hits"
}

# From Bash 3.2 on, a quoted text on the right of `=~` is no pattern. Use `grep -E`.
function test_src_has_no_regex_match_operator() {
  assert_empty "$(bashunit::compat::ungated_offenders '\[\[[^]]*=~' 0)"
}

# Associative arrays are Bash 4.0+. Use parallel indexed arrays instead.
function test_src_has_no_associative_arrays() {
  assert_empty "$(bashunit::compat::ungated_offenders \
    '(declare|local|typeset)[[:space:]]+(-[a-zA-Z]*A)' 40)"
}

# ${var,,} / ${var^^} is Bash 4.0+, also as `${1,,}` and `${@,,}`. Use tr.
function bashunit::compat::case_conversion_pattern() {
  echo '\$\{([A-Za-z_][A-Za-z0-9_]*|[0-9]+|[@*])(\[[^]]*\])?(,,|\^\^|,|\^)\}'
}

function test_src_has_no_parameter_expansion_case_conversion() {
  assert_empty "$(bashunit::compat::ungated_offenders \
    "$(bashunit::compat::case_conversion_pattern)" 40)"
}

function test_the_case_conversion_rule_sees_every_parameter_spelling() {
  local dir
  dir="$(bashunit::temp_dir)"
  {
    echo 'lower=${var,,}'
    echo 'upper=${var^^}'
    echo 'positional=${1,,}'
    echo 'all_args=${@,,}'
    echo 'star_args=${*,,}'
    echo 'element=${arr[0],,}'
    echo 'first_char=${var^}'
  } >"$dir/case_conversion.sh"

  local hits
  hits="$(bashunit::compat::offenders_in "$dir" \
    "$(bashunit::compat::case_conversion_pattern)")"

  local line
  local missed=""
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    case "$hits" in
    *"$line"*) ;;
    *) missed="$missed $line" ;;
    esac
  done <<<"$(printf '%s\n' 'lower=' 'upper=' 'positional=' 'all_args=' 'star_args=' 'element=' 'first_char=')"

  assert_empty "$missed"
}

function test_the_case_conversion_rule_ignores_other_expansions() {
  local dir
  dir="$(bashunit::temp_dir)"
  {
    echo 'default=${var:-,}'
    echo 'length=${#var}'
    echo 'joined=${arr[*]}'
  } >"$dir/not_case_conversion.sh"

  assert_empty "$(bashunit::compat::offenders_in "$dir" \
    "$(bashunit::compat::case_conversion_pattern)")"
}

# ${array[-1]} is Bash 4.3+. Use ${array[${#array[@]}-1]} instead.
function test_src_has_no_negative_array_subscripts() {
  assert_empty "$(bashunit::compat::ungated_offenders '\$\{[A-Za-z_][A-Za-z0-9_]*\[-[0-9]' 43)"
}

# &>> is Bash 4.0+. Use `>> file 2>&1` instead.
function test_src_has_no_append_both_streams_redirect() {
  assert_empty "$(bashunit::compat::ungated_offenders '&>>' 0)"
}

# BASHPID is Bash 4.0+, and a subshell has the $$ of its parent. Use a number that the main
# shell gives, or mktemp.
function test_src_has_no_bashpid() {
  assert_empty "$(bashunit::compat::ungated_offenders 'BASHPID' 40)"
}

# mapfile/readarray are Bash 4.0+. Use a `while IFS= read -r` loop instead.
function test_src_has_no_mapfile_or_readarray() {
  assert_empty "$(bashunit::compat::ungated_offenders \
    '(^|[^[:alnum:]_])(mapfile|readarray)([^[:alnum:]_]|$)' 40)"
}

# declare -n / local -n are Bash 4.3+. Use a return slot, see .agnostic-ai/rules/return-slots.md.
function test_src_has_no_namerefs() {
  assert_empty "$(bashunit::compat::ungated_offenders \
    '(declare|local|typeset)[[:space:]]+(-[a-zA-Z]*n)[[:space:]]' 43)"
}

# coproc is Bash 4.0+.
function test_src_has_no_coproc() {
  assert_empty "$(bashunit::compat::ungated_offenders '(^|[^[:alnum:]_])coproc([^[:alnum:]_]|$)' 40)"
}

# ${var@Q} and friends are Bash 4.4+.
function test_src_has_no_parameter_transformations() {
  assert_empty "$(bashunit::compat::ungated_offenders '\$\{[A-Za-z_][A-Za-z0-9_]*@[QEPAKa]\}' 44)"
}

# Bash 5.3.9 on macOS crashes on `x=$(LC_ALL=C echo hi)`, and no CI job has that version. Use
# `env LC_ALL=C cmd`.
function test_src_has_no_temporary_locale_assignment_prefix() {
  local pattern='(^|[;&|(])[[:space:]]*((LC_[A-Z_]+|LANG)=[^[:space:]]*[[:space:]]+)+[^[:space:]=]'

  assert_empty "$(bashunit::compat::ungated_offenders "$pattern" 0)"
}


# On Bash 3.0, a failing external command or subshell reports success while
# pipefail is on, so a check that runs one passes silently. Only code that tests
# the version may turn it on. The help text quotes it in brackets.
function bashunit::compat::pipefail_lines() {
  grep -HE -- '-[a-zA-Z]*o[[:space:]]+(-[a-zA-Z]+[[:space:]]+)*pipefail([^)]|$)' "$@" |
    grep -vE '^[^:]+:[[:space:]]*#' | sed 's/:[[:space:]]*/:/' | sort
}

function test_pipefail_is_only_turned_on_after_a_version_check() {
  local files
  files="$(find src -name '*.sh' -type f)"

  # shellcheck disable=SC2086 # one path per word
  assert_same "src/runner/context.sh:set -o pipefail" \
    "$(bashunit::compat::pipefail_lines $files)"
  # release.sh is left out: Bash 3.0 cannot parse it.
  assert_same $'bashunit:*) set -o pipefail ;;
build.sh:*) set -o pipefail ;;
install.sh:*) set -o pipefail ;;
tools/generate-cli.sh:*) set -o pipefail ;;' \
    "$(bashunit::compat::pipefail_lines bashunit build.sh install.sh tools/*.sh)"
}

function test_the_pipefail_rule_sees_every_spelling() {
  local file
  file="$(bashunit::temp_dir)/spellings.sh"
  printf '%s\n' 'set -e -o pipefail' 'set -eu -o pipefail' 'set -o errexit -o pipefail' \
    'shopt -so pipefail' 'shopt -o -s pipefail' 'true && set -o pipefail' \
    'if x; then set -euo pipefail; fi' >"$file"

  assert_same 7 "$(bashunit::compat::pipefail_lines "$file" | grep -c .)"
}

# src/ has no wrong line, so these tests use files of their own.

# Writes $2 into a fixture file under a fresh directory and echoes the directory.
function _gate_fixture() { # $1 = basename, $2 = contents
  local dir
  dir="$(bashunit::temp_dir)"
  printf '%s\n' "$2" >"$dir/$1.sh"
  printf '%s' "$dir"
}

# `printf -v` is Bash 3.1, so tier 31 is exactly enough.
function test_a_construct_is_allowed_inside_a_gate_of_its_own_tier() {
  local dir
  dir="$(_gate_fixture gated 'if [ "$_BASHUNIT_BASH_GE_31" = 1 ]; then
  printf -v out "%s" "x"
fi')"

  assert_empty "$(bashunit::compat::ungated_offenders_in "$dir" \
    'printf[[:space:]]+(-[a-zA-Z]*v)' 31)"
}

function test_a_construct_is_allowed_inside_a_higher_gate() {
  local dir
  dir="$(_gate_fixture higher 'if [ "$_BASHUNIT_BASH_GE_50" = 1 ]; then
  printf -v out "%s" "x"
fi')"

  assert_empty "$(bashunit::compat::ungated_offenders_in "$dir" \
    'printf[[:space:]]+(-[a-zA-Z]*v)' 31)"
}

function test_a_construct_is_rejected_when_it_is_not_gated_at_all() {
  local dir
  dir="$(_gate_fixture ungated 'printf -v out "%s" "x"')"

  assert_contains "ungated.sh" "$(bashunit::compat::ungated_offenders_in "$dir" \
    'printf[[:space:]]+(-[a-zA-Z]*v)' 31)"
}

function test_a_construct_is_rejected_under_a_lower_gate() {
  local dir
  dir="$(_gate_fixture too_low 'if [ "$_BASHUNIT_BASH_GE_31" = 1 ]; then
  declare -A map
fi')"

  assert_contains "too_low.sh" "$(bashunit::compat::ungated_offenders_in "$dir" \
    '(declare|local|typeset)[[:space:]]+(-[a-zA-Z]*A)' 40)"
}

# An older Bash runs the else-branch.
function test_a_construct_is_rejected_in_the_else_branch_of_a_gate() {
  local dir
  dir="$(_gate_fixture else_branch 'if [ "$_BASHUNIT_BASH_GE_31" = 1 ]; then
  out="x"
else
  printf -v out "%s" "x"
fi')"

  assert_contains "else_branch.sh" "$(bashunit::compat::ungated_offenders_in "$dir" \
    'printf[[:space:]]+(-[a-zA-Z]*v)' 31)"
}

function test_a_construct_is_rejected_after_the_gate_closes() {
  local dir
  dir="$(_gate_fixture after_fi 'if [ "$_BASHUNIT_BASH_GE_31" = 1 ]; then
  out="x"
fi
printf -v out "%s" "x"')"

  assert_contains "after_fi.sh" "$(bashunit::compat::ungated_offenders_in "$dir" \
    'printf[[:space:]]+(-[a-zA-Z]*v)' 31)"
}

function test_an_indented_gate_header_gates_nothing() {
  local dir
  dir="$(_gate_fixture indented 'function f() {
  if [ "$_BASHUNIT_BASH_GE_31" = 1 ]; then
    printf -v out "%s" "x"
  fi
}')"

  assert_contains "indented.sh" "$(bashunit::compat::ungated_offenders_in "$dir" \
    'printf[[:space:]]+(-[a-zA-Z]*v)' 31)"
}

function test_a_non_canonical_gate_header_gates_nothing() {
  local dir
  dir="$(_gate_fixture non_canonical 'if [ "$_BASHUNIT_BASH_GE_31" = "1" ]; then
  printf -v out "%s" "x"
fi')"

  assert_contains "non_canonical.sh" "$(bashunit::compat::ungated_offenders_in "$dir" \
    'printf[[:space:]]+(-[a-zA-Z]*v)' 31)"
}

function test_a_pragma_comment_cannot_smuggle_a_construct_in() {
  local dir
  dir="$(_gate_fixture pragma 'printf -v out "%s" "x" # bashunit: bash4')"

  assert_contains "pragma.sh" "$(bashunit::compat::ungated_offenders_in "$dir" \
    'printf[[:space:]]+(-[a-zA-Z]*v)' 31)"
}

# An older Bash cannot read a file with these, wherever they stand.
function test_a_tier_zero_construct_is_rejected_even_inside_the_highest_gate() {
  local dir
  dir="$(_gate_fixture parse_time 'if [ "$_BASHUNIT_BASH_GE_50" = 1 ]; then
  arr+=(x)
  cmd &>>log
fi')"

  local pattern
  pattern="$(bashunit::compat::append_prefix_pattern)"'\('

  assert_contains "parse_time.sh" "$(bashunit::compat::ungated_offenders_in "$dir" \
    "$pattern" 0)"
  assert_contains "parse_time.sh" "$(bashunit::compat::ungated_offenders_in "$dir" \
    '&>>' 0)"
}

# An unclosed gate must not leak into the next file scanned.
function test_a_gate_does_not_carry_over_into_the_next_file() {
  local dir
  dir="$(bashunit::temp_dir)"
  printf '%s\n' 'if [ "$_BASHUNIT_BASH_GE_50" = 1 ]; then
  out="x"' >"$dir/a_unclosed.sh"
  printf '%s\n' 'printf -v out "%s" "x"' >"$dir/b_next.sh"

  assert_contains "b_next.sh" "$(bashunit::compat::ungated_offenders_in "$dir" \
    'printf[[:space:]]+(-[a-zA-Z]*v)' 31)"
}

# With a typo in the name, each Bash would use the slow body, and nothing would show it.
function test_every_gate_in_src_names_a_declared_flag() {
  local used declared missing
  used="$(find src -name '*.sh' -type f -print0 |
    xargs -0 grep -hoE '_BASHUNIT_BASH_GE_[0-9]+' | LC_ALL=C sort -u)"
  declared="$(grep -hoE '^_BASHUNIT_BASH_GE_[0-9]+' src/system/bash.sh | LC_ALL=C sort -u)"

  missing=""
  local flag
  while IFS= read -r flag; do
    [ -z "$flag" ] && continue
    case "$declared" in
    *"$flag"*) ;;
    *) missing="$missing $flag" ;;
    esac
  done <<EOF
$used
EOF

  assert_empty "$missing"
}

# The entry point sources each file, so the job with Bash 3.0 checks this too.
function test_every_src_file_parses_with_the_running_bash() {
  local file
  local failures=""

  while IFS= read -r file; do
    [ -z "$file" ] && continue
    bash -n "$file" 2>/dev/null || failures="$failures $file"
  done <<EOF
$(find src -name '*.sh' -type f)
EOF

  assert_empty "$failures"
}


# A token from `$$` is the same in each worker. RANDOM is no way out: on macOS with Bash 3.2, the
# workers of a parallel run read the same numbers.
function test_a_subshell_inherits_the_parent_pid() {
  assert_same "$$" "$(printf '%s' "$$")"
}

# So code that changes extdebug does it in a subshell, or has to set both options again.
function test_unsetting_extdebug_clears_error_tracing_from_bash_44() {
  local state
  state=$(
    set -E
    set -T
    shopt -s extdebug
    shopt -u extdebug
    e=off
    t=off
    # Parameter expansion, not `case`: a `)` in a case pattern inside `$( )`
    # is a parse error on Bash 3.2, which closes the substitution early.
    if [ "${-#*E}" != "$-" ]; then e=on; fi
    if [ "${-#*T}" != "$-" ]; then t=on; fi
    echo "$e/$t"
  )

  local expected="on/on"
  if [ "${BASH_VERSINFO[0]:-0}" -gt 4 ]; then
    expected="off/off"
  elif [ "${BASH_VERSINFO[0]:-0}" -eq 4 ] && [ "${BASH_VERSINFO[1]:-0}" -ge 4 ]; then
    expected="off/off"
  fi

  assert_same "$expected" "$state"
}
