#!/usr/bin/env bash
set -euo pipefail

# A test can have a double of any program, so bashunit must not call one by its name:
# `assert_files_equals` passed for different files in a test with a double of `diff`. It
# calls bashunit::dependencies::run <program>, or a path that it found at the start, such
# as "$AWK".

PROGRAMS="awk base64 basename bc cat cksum cp cut date diff dirname env find git grep head jq
ln ls mkdir mktemp mv od openssl perl pgrep pkill ps readlink rm sed sleep sort stat tail tee
touch tr uname wc xargs"

# What runs before the test files, or without any.
NOT_WITH_TEST_FILES="src/cli/ src/dev/ src/main/assert.sh src/main/watch.sh
src/console/header.sh src/config/scratch.sh src/config/settings.sh src/config/suites.sh
src/runner/sandbox.sh src/state/payload.sh src/system/check_os.sh src/coverage/"

# Prints "<file>:<line>: <text>" for each call of a program by its name.
# Arguments: $@ - shell files
function _calls_by_name() {
  local names
  # shellcheck disable=SC2086 # One word for each program.
  names=$(printf '%s|' $PROGRAMS)
  # Not in comments, in the patterns of a case, and in awk programs, which start behind the
  # last quote of a line and end at a line that starts with a quote.
  env LC_ALL=C awk -v names="${names%|}" '
    BEGIN {
      start = "(^|[|&;{!]|[$][(]|(^|[ \t])(then|do|else|if|while|until))[ \t]*"
      # With two ways to match a character, mawk takes hours.
      assignments = "([A-Za-z_][A-Za-z_0-9]*=(\"[^\"]*\"|[^ \t(\"])*[ \t]+)*"
      call = start assignments "(" names ")([ \t]|$)"
    }
    FNR == 1 { program = 0 }
    program { if ($0 ~ /^[ \t]*\047/) program = 0; else next }
    /^[ \t]*(#|[a-z0-9 |-]+\))/ { next }
    $0 ~ call { print FILENAME ":" FNR ": " $0 }
    /(awk|AWK"|perl)([ \t].*)?[ \t"]\047[^\047]*$/ { program = 1 }
  ' "$@"
}

function test_src_calls_no_program_by_its_name() {
  local file folder files
  files=()
  while IFS= read -r file; do
    for folder in $NOT_WITH_TEST_FILES; do
      case "$file" in "$folder"*) continue 2 ;; esac
    done
    files[${#files[@]}]=$file
  done < <(find src -name '*.sh' -type f | LC_ALL=C sort)

  assert_greater_than 60 "${#files[@]}"
  assert_empty "$(_calls_by_name "${files[@]}")"
}

function test_the_check_finds_the_calls() {
  local file
  file="$(bashunit::temp_file)"
  cat >"$file" <<'SH'
# date in a comment
now=$(date +%s)
printf '%s' "$1" | sed 's/a/b/' | "$GREP" -c b
if ! diff -q a b; then rm -f a; fi
bashunit::dependencies::run date +%s
command -v jq
"$AWK" '
  { sort (x) }
'
  mkdir -p "$dir"
the date is late
A="$1" B=2 awk 'END { print NR }'
now=date
  sort | uniq) ;;
SH

  assert_same "2 3 4 10 12" "$(_calls_by_name "$file" | cut -d: -f2 | tr '\n' ' ' | sed 's/ $//')"
}
