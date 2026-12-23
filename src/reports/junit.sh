#!/usr/bin/env bash

# JUnit XML report writer. One <testsuite> per test file, because that is the
# unit Jenkins, GitLab, Azure and dorny/test-reporter group results by; a flat
# suite collapsed every run into one undifferentiated bucket.

_BASHUNIT_REPORTS_XML_ESCAPE_OUT=""

# Writes a text for XML into the slot, without colors and without the control characters
# that XML does not allow.
# Arguments: $1 - the text
function bashunit::reports::__xml_escape_to_slot() {
  local text=$1
  case "$text" in
  *[[:cntrl:]]*) ;;
  *)
    if [ "${#text}" -lt 500 ]; then
      # The & first, or the ones of the others would be escaped again.
      text=${text//&/\&amp;}
      text=${text//</\&lt;}
      text=${text//>/\&gt;}
      text=${text//\"/\&quot;}
      _BASHUNIT_REPORTS_XML_ESCAPE_OUT=${text//\'/\&apos;}
      return 0
    fi
    ;;
  esac
  # Bash 3 takes minutes to replace something in a long text.
  _BASHUNIT_REPORTS_XML_ESCAPE_OUT=$(printf '%s\n' "$text" |
    bashunit::dependencies::run env LC_ALL=C awk -v BINMODE=3 '{
    gsub(/\033\[[0-9;]*[A-Za-z]/, "")
    gsub(/[\001-\010\013\014\016-\037]/, "")
    gsub(/&/, "\\&amp;")
    gsub(/</, "\\&lt;")
    gsub(/>/, "\\&gt;")
    gsub(/"/, "\\&quot;")
    gsub(/\047/, "\\&apos;")
    print
  }')
}

# Format S.mmm seconds with a literal decimal point, avoiding locale-dependent
# output and an external calculation for each testcase.
_BASHUNIT_REPORTS_MS_TO_S_OUT=""
function bashunit::reports::__ms_to_s() {
  local ms="${1:-0}"
  case "$ms" in
    '' | *[!0-9]*) ms=0 ;;
  esac
  local rest="00$((ms % 1000))"
  _BASHUNIT_REPORTS_MS_TO_S_OUT="$((ms / 1000)).${rest: -3}"
}

# Test file path to the dotted classname consumers group by:
# tests/unit/assert/core_test.sh -> tests.unit.assert.core_test
_BASHUNIT_REPORTS_CLASSNAME_OUT=""
function bashunit::reports::__junit_classname() {
  local path="$1"
  path="${path#./}"
  path="${path%.sh}"
  _BASHUNIT_REPORTS_CLASSNAME_OUT="${path//\//.}"
}

_BASHUNIT_REPORTS_HEADLINE_OUT=""

# Writes a failure as one line into the slot, such as "Expected 'a' but got 'b'". Many
# tools that read JUnit show nothing else.
# Arguments: $1 - the message without colors
function bashunit::reports::__failure_headline_to_slot() {
  local banner="" headline="" expected="" labels=0 line text
  while IFS= read -r line; do
    text=${line#"${line%%[![:space:]]*}"}
    if [ -z "$banner" ] && [ "$labels" -eq 0 ]; then
      # Repeats the name of the test.
      case "$line" in '✗ Failed:'* | '✗ Error:'*) banner=$line && continue ;; esac
    fi
    case "$line" in
    "      "*)
      # The lines of a value below its label. The first one stands for all of them.
      case "$headline" in
      *"'") ;;
      *) headline="$headline '${text}…'" ;;
      esac
      ;;
    *)
      case "$headline" in " Message:"*) break ;; esac
      if [ "$labels" -ge 2 ]; then
        # Two texts that start the same: the first line that differs tells more.
        [ "$headline" = "$expected but got ${expected# Expected }" ] || break
        case "$line" in
        *"[-"* | *"{+"*) headline="$headline: $text" && break ;;
        *) continue ;;
        esac
      fi
      labels=$((labels + 1))
      headline="$headline ${text/#but got  /but got }"
      case "$headline" in
      " Expected" | " Expected '"* | " Message:") ;;
      *) break ;;
      esac
      [ "$labels" -gt 1 ] || expected=$headline
      ;;
    esac
  done <<<"$1"
  headline=${headline# }
  _BASHUNIT_REPORTS_HEADLINE_OUT=${headline:-$banner}
}

##
# Writes the JUnit XML report to the given file.
# Arguments: $1 - output file
##
function bashunit::reports::generate_junit_xml() {
  bashunit::reports::print_junit_xml >"$1"
}

_BASHUNIT_REPORTS_JUNIT_REASON_OUT=""

# Writes the attribute of a <skipped> element into the slot, or returns 1 for a test that
# has none.
# Arguments: $1 - the status, $2 - the reason, if any
function bashunit::reports::__junit_skip_reason_to_slot() {
  local reason=$2
  case "$1" in
  skipped) ;;
  incomplete) reason="Test incomplete${reason:+: $reason}" ;;
  risky) reason="Test has no assertions (risky)" ;;
  *) return 1 ;;
  esac
  _BASHUNIT_REPORTS_JUNIT_REASON_OUT=""
  if [ -n "$reason" ]; then
    bashunit::reports::__xml_escape_to_slot "$reason"
    _BASHUNIT_REPORTS_JUNIT_REASON_OUT=" message=\"$_BASHUNIT_REPORTS_XML_ESCAPE_OUT\""
  fi
}

# Prints the <testcase> of a test.
# Arguments: $1 - its row, $2 - its file and $3 - the class name, both escaped
function bashunit::reports::__print_junit_case() {
  local status="${_BASHUNIT_REPORTS_TEST_STATUSES[$1]:-}"
  local failure_message="${_BASHUNIT_REPORTS_TEST_FAILURES[$1]:-}"
  local test_output="${_BASHUNIT_REPORTS_TEST_OUTPUTS[$1]:-}"

  bashunit::reports::__ms_to_s "${_BASHUNIT_REPORTS_TEST_DURATIONS[$1]:-0}"
  bashunit::reports::__xml_escape_to_slot "${_BASHUNIT_REPORTS_TEST_NAMES[$1]:-}"
  printf '    <testcase classname="%s" name="%s"\n        file="%s" time="%s">\n' \
    "$3" "$_BASHUNIT_REPORTS_XML_ESCAPE_OUT" "$2" "$_BASHUNIT_REPORTS_MS_TO_S_OUT"

  case "$status" in
  failed)
    bashunit::reports::__failure_headline_to_slot "$(bashunit::reports::__strip_ansi "$failure_message")"
    bashunit::reports::__xml_escape_to_slot "$_BASHUNIT_REPORTS_HEADLINE_OUT"
    printf '      <failure message="%s" type="AssertionFailed">' "$_BASHUNIT_REPORTS_XML_ESCAPE_OUT"
    bashunit::reports::__xml_escape_to_slot "$failure_message"
    printf '%s</failure>\n' "$_BASHUNIT_REPORTS_XML_ESCAPE_OUT"
    ;;
  flaky)
    # Jenkins and GitLab render flakyFailure natively, and it does not count
    # towards failures="" -- which is the point: the test passed.
    bashunit::reports::__xml_escape_to_slot "$failure_message"
    printf '      <flakyFailure message="Test passed after %s retries">%s</flakyFailure>\n' \
      "${_BASHUNIT_REPORTS_TEST_RETRIES[$1]:-0}" "$_BASHUNIT_REPORTS_XML_ESCAPE_OUT"
    ;;
  *)
    if bashunit::reports::__junit_skip_reason_to_slot "$status" "$failure_message"; then
      printf '      <skipped%s/>\n' "$_BASHUNIT_REPORTS_JUNIT_REASON_OUT"
    fi
    ;;
  esac

  if [ -n "$test_output" ]; then
    bashunit::reports::__xml_escape_to_slot "$test_output"
    printf '      <system-out>%s</system-out>\n' "$_BASHUNIT_REPORTS_XML_ESCAPE_OUT"
  fi
  printf '    </testcase>\n'
}

##
# Renders the JUnit XML report on stdout, for `--output junit`.
##
function bashunit::reports::print_junit_xml() {
  local timestamp
  timestamp=$(bashunit::dependencies::run date '+%Y-%m-%dT%H:%M:%S')

  # The tests of a file are a suite, in the order of the first test of each file. In a
  # parallel run they are mixed, so a suite knows its first and last row, and each row the
  # next one of its suite. Bash 3 is slow with a text that grows with each test.
  local suite_files suite_tests suite_failures suite_skipped suite_time suite_first suite_last next_row
  suite_files=()
  suite_tests=()
  suite_failures=()
  suite_skipped=()
  suite_time=()
  suite_first=()
  suite_last=()
  next_row=()

  local total_failures=0
  local total_skipped=0
  local total_time_ms=0

  local i s
  for i in "${!_BASHUNIT_REPORTS_TEST_NAMES[@]}"; do
    local file="${_BASHUNIT_REPORTS_TEST_FILES[$i]:-}"
    local duration_ms="${_BASHUNIT_REPORTS_TEST_DURATIONS[$i]:-0}"
    case "$duration_ms" in '' | *[!0-9]*) duration_ms=0 ;; esac

    # From the last one, because the tests of a file are close together.
    s=$((${#suite_files[@]} - 1))
    while [ "$s" -ge 0 ] && [ "${suite_files[$s]}" != "$file" ]; do s=$((s - 1)); done
    if [ "$s" -lt 0 ]; then
      s=${#suite_files[@]}
      suite_files[s]="$file"
      suite_tests[s]=0
      suite_failures[s]=0
      suite_skipped[s]=0
      suite_time[s]=0
      suite_first[s]=$i
    else
      next_row[${suite_last[$s]}]=$i
    fi
    suite_last[s]=$i

    suite_tests[s]=$((suite_tests[s] + 1))
    suite_time[s]=$((suite_time[s] + duration_ms))
    total_time_ms=$((total_time_ms + duration_ms))
    case "${_BASHUNIT_REPORTS_TEST_STATUSES[$i]:-}" in
    failed)
      suite_failures[s]=$((suite_failures[s] + 1))
      total_failures=$((total_failures + 1))
      ;;
    skipped | incomplete | risky)
      suite_skipped[s]=$((suite_skipped[s] + 1))
      total_skipped=$((total_skipped + 1))
      ;;
    esac
  done

  bashunit::reports::__ms_to_s "$total_time_ms"
  echo "<?xml version=\"1.0\" encoding=\"UTF-8\"?>"
  echo "<testsuites name=\"bashunit\" tests=\"${#_BASHUNIT_REPORTS_TEST_NAMES[@]}\" failures=\"$total_failures\"" \
    "skipped=\"$total_skipped\" errors=\"0\" time=\"$_BASHUNIT_REPORTS_MS_TO_S_OUT\">"

  for s in ${suite_files[@]+"${!suite_files[@]}"}; do
    # A path can have a " or an & as well.
    bashunit::reports::__xml_escape_to_slot "${suite_files[$s]}"
    file=$_BASHUNIT_REPORTS_XML_ESCAPE_OUT
    bashunit::reports::__junit_classname "$file"
    bashunit::reports::__ms_to_s "${suite_time[$s]}"
    echo "  <testsuite name=\"$file\" tests=\"${suite_tests[$s]}\"" \
      "failures=\"${suite_failures[$s]}\" skipped=\"${suite_skipped[$s]}\" errors=\"0\"" \
      "time=\"$_BASHUNIT_REPORTS_MS_TO_S_OUT\" timestamp=\"$timestamp\">"
    i=${suite_first[$s]}
    while [ -n "$i" ]; do
      bashunit::reports::__print_junit_case "$i" "$file" "$_BASHUNIT_REPORTS_CLASSNAME_OUT"
      i=${next_row[$i]:-}
    done
    echo "  </testsuite>"
  done

  echo "</testsuites>"
}
