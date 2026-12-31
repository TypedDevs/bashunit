#!/usr/bin/env bash

# The awk rules and the Bash ones have to agree on each line of each shell file in the repo:
# whether it is executable, whether it only has a case pattern, and whether its statement goes on
# in the next line. The state at the end of a file is compared too, and nothing may be open there.

function set_up_before_script() {
  ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
  LF="
"
}

# Reports every line of $1 with awk as "<lineno> <executable> <pattern> <open>", then a
# final "end <stack> <heredoc>" holding the scanner state the file left behind.
# $2 overrides the rule source, which is how the mutation below is injected.
function awk_classification() { # $1 = file, $2 = optional rule source
  local rules="${2:-$(bashunit::coverage::awk_rules)}"
  local out status=0
  out=$(env LC_ALL=C "$AWK" "$rules"'
    BEGIN { bu_scan_reset() }
    { pattern = bu_scan_case_pattern($0)
      printf "%s %s %s %s\n", FNR, bu_is_executable($0), pattern, bu_scan_open() }
    END { printf "end %s %s\n", bu_scan_stack(), _bu_hd }
  ' "$1") || status=$?

  # An awk that fails prints nothing, which would look like a difference in each line.
  if [ "$status" -ne 0 ]; then
    printf 'AWK-FAILED(exit %s) on %s\n' "$status" "$1"
    return 0
  fi

  if [ -n "$out" ]; then
    printf '%s\n' "$out"
  fi
}

# Reports every line of $1 with the Bash reference, same format.
function bash_classification() { # $1 = file
  local lineno=0 line executable pattern open
  bashunit::coverage::scan_reset
  while IFS= read -r line || [ -n "$line" ]; do
    lineno=$((lineno + 1))
    executable=0
    bashunit::coverage::is_executable_line "$line" "$lineno" && executable=1
    pattern=0
    bashunit::coverage::scan_case_pattern "$line" && pattern=1
    open=0
    bashunit::coverage::scan_is_open && open=1
    printf '%s %s %s %s\n' "$lineno" "$executable" "$pattern" "$open"
  done <"$1"
  printf 'end %s %s\n' \
    "$_BASHUNIT_COVERAGE_SCAN_STACK" "$_BASHUNIT_COVERAGE_SCAN_HEREDOC"
}

# Only for the message, because diff costs a process per file.
function diff_of() { # $1 = bash side, $2 = awk side
  local a b
  a=$(bashunit::temp_file diff_a)
  b=$(bashunit::temp_file diff_b)
  printf '%s\n' "$1" >"$a"
  printf '%s\n' "$2" >"$b"
  diff "$a" "$b" 2>&1 || true
}


function test_both_rule_sets_agree_on_every_shell_file_in_the_repo() {
  bashunit::skip_on windows "460 awk forks per run takes minutes under Git Bash"

  local disagreements=""
  # In a file that Bash can read, everything is closed at the end. If not, the scanner is wrong.
  local unclean=""
  local file tmp_a tmp_b
  tmp_a=$(bashunit::temp_file cls_a)
  tmp_b=$(bashunit::temp_file cls_b)
  for file in $(cd "$ROOT_DIR" && git ls-files '*.sh'); do
    # Files and no `diff <(...) <(...)`, whose descriptors can fail on a busy machine. The shell
    # compares them, so only a difference costs a process.
    local bash_out awk_out diff_out
    bash_classification "$ROOT_DIR/$file" >"$tmp_a" &
    awk_classification "$ROOT_DIR/$file" >"$tmp_b"
    wait
    bash_out=$(<"$tmp_a")
    awk_out=$(<"$tmp_b")

    if [ "$bash_out" != "$awk_out" ]; then
      diff_out=$(diff_of "$bash_out" "$awk_out")
      disagreements="$disagreements
$file
$diff_out"
    fi

    local end_state="${bash_out##*"$LF"}"
    if [ "$end_state" != "end  " ]; then
      unclean="$unclean
$file left $end_state"
    fi
  done

  assert_empty "$disagreements"
  assert_empty "$unclean"
}

# Without one rule, the program still runs, so the test fails because of a difference and not
# because of an error of awk.
function test_the_differential_catches_a_broken_awk_rule() {
  local fixture
  fixture="$(bashunit::temp_file)"
  printf '# a comment\nx=1\n' >"$fixture"

  local mutated_rules
  mutated_rules=$(bashunit::coverage::awk_rules |
    sed 's|if (substr(trimmed, 1, 1) == "#") { return 0 }||')

  local mutated reference
  mutated=$(awk_classification "$fixture" "$mutated_rules")
  reference=$(bash_classification "$fixture")

  # The mutation must still produce a working classifier, just a wrong one.
  assert_not_empty "$mutated"
  assert_not_equals "$reference" "$mutated"
}

function test_the_rule_sets_agree_on_the_quirk_cases() {
  local fixture
  fixture="$(bashunit::temp_file)"
  {
    printf '%s\n' 'x=$(foo)'
    printf '%s\n' 'x=$(printf "%s\n")'
    printf '%s\n' '  --option)'
    printf '%s\n' '  *) # note'
    # shellcheck disable=SC1003  # a lone backslash is the case being tested
    printf '%s\n' '\'
    printf '%s\n' '	'
    printf '%s\n' 'done < file'
    printf '%s\n' 'done'
    printf '%s\n' 'function bashunit::x() {'
    printf '%s\n' 'name() {'
    printf '%s\n' '((i++))'
    # The scanner's own quirks: an array literal spans, a substitution does not,
    # and a quote is only a quote where the shell reads one.
    printf '%s\n' 'arr=('
    printf '%s\n' '  "one"'
    printf '%s\n' ')'
    printf '%s\n' "s='multi"
    printf '%s\n' "line'"
    printf '%s\n' "echo hi  # don't"
    printf '%s\n' 'y="$(f '"'"'a"b'"'"')"'
    printf '%s\n' 'cat <<-EOF'
    printf '\t%s\n' 'body'
    printf '\t%s\n' 'EOF'
    printf '%s\n' 'read -r v <<<"here"'
    printf '%s\n' 'x="$(' '  values=(' '    "one"' '    "two"' '  )' '  if false; then' '    : skipped' '  fi' ')"'
    printf '%s\n' 'x=(' '  <(' '    : command' '  )' ')'
    printf '%s\n' 'result="$(' '  case "$value" in' '    x)' '      if false; then' \
      '        echo skipped_case_child' '      fi' '      ;;' '  esac' ')"'
    printf '%s\n' 'result="$(' '  case x in' '    x) case y in' '      y) : ;;' \
      '    esac ;;' '    z)' '      if false; then' '        echo skipped_nested_case' \
      '      fi' '      ;;' '  esac' ')"'
    printf '%s\n' 'result="$(' '  case case in' '    case)' '      : arm' \
      '      ;;' '  esac' ')"'
    printf '%s\n' 'result="$(' '  case x in' '    (x) case y in' '      y) : ;;' \
      '    esac ;;' '  esac' ')"'
    printf '%s\n' 'result="$(' '  case in in (x) case y in' '    y) : ;;' \
      '  esac ;;' '  esac' ')"'
    printf '%s\n' 'result="$(' '  case z in' '    foo|esac)' '      : arm' \
      '      ;;' '  esac' ')"'
    printf '%s\n' 'result="$(' '  if case x in' '    x) false ;;' '  esac' \
      '  then :; fi' '  while case x in' '    x) false ;;' '  esac' \
      '  do :; done' '  until case x in' '    x) false ;;' '  esac' \
      '  do :; done' ')"'
    # shellcheck disable=SC1003  # literal trailing backslash in child command
    printf '%s\n' 'result="$(' '  printf ran \' ')"' 'result="$(' \
      '  if false; then' '    echo skipped_after_child_continuation' '  fi' ')"'
    # shellcheck disable=SC1003  # literal trailing backslash before heredoc
    printf '%s\n' 'return 0 <<EOF \' 'payload' 'EOF' 'echo after_heredoc'
    printf '%s\n' 'value=$((' '  case' '  + 1' '))' 'items=(' '  one' ')'
    printf '%s\n' 'case x in x) printf "%s" "esac" ;; esac'
    printf '%s\n' 'case x in x) :;;esac'
    # shellcheck disable=SC1003  # a pattern that goes on in the next line
    printf '%s\n' 'case x in' '  (a)' '    (ls)' '    ;; (b) # comment' '    echo K: "$x"' '    ;&' '  (c | \' \
      '    "d' 'e")' '    ls ;;&' '  (@(f|g))' '  (`ls`)' '  ("$(ls)" | \' '    h)' '  (i) ls ;;' '' '  # comment' \
      '  (esac)' '    cat <<EOF ;;' '(j)' ';; (k)' 'EOF' '  (l)' '    ;;' \
      '  m) ;;' '  n);;#o' '  (p) ;& # q' '  r) ;;&' '  s) : ;;' '  t) ; ;' '  *) ;; esac' '(ls)'
    printf '%s\n' 'case x in x) : ;; esac # comment ('
    printf '%s\n' 'x=$((1 << 2))' 'x="$((1 << 2))"' '((x = (1 << 2)))'
    printf '%s\n' 'x=$((1 <<(2 << 1)))' 'echo done'
    # shellcheck disable=SC1003  # literal backslash at the end of a comment
    printf '%s\n' 'echo ran # comment \' 'echo next'
  } >"$fixture"

  assert_same "$(bash_classification "$fixture")" "$(awk_classification "$fixture")"
}

function test_the_differential_catches_a_broken_awk_scanner_rule() {
  local fixture
  fixture="$(bashunit::temp_file)"
  printf '%s\n' 'arr=(' '  "one"' ')' >"$fixture"

  local mutated_rules
  mutated_rules=$(bashunit::coverage::awk_rules |
    sed 's|(prev == "=") ? "A" : "P"|"P"|')

  local mutated reference
  mutated=$(awk_classification "$fixture" "$mutated_rules")
  reference=$(bash_classification "$fixture")

  assert_not_empty "$mutated"
  assert_not_equals "$reference" "$mutated"
}

function test_a_failing_awk_is_reported_as_a_failure_not_a_disagreement() {
  local out
  out=$(awk_classification "/definitely/not/a/file.sh")

  assert_contains "AWK-FAILED" "$out"
}
