#!/usr/bin/env bash

# JUnit XML report writer. One <testsuite> per test file, because that is the
# unit Jenkins, GitLab, Azure and dorny/test-reporter group results by; a flat
# suite collapsed every run into one undifferentiated bucket.

function bashunit::reports::__xml_escape() {
  local text="$1"
  # Strip ANSI escape sequences and control characters invalid in XML 1.0,
  # then escape XML special characters (& first to avoid double-escaping)
  bashunit::reports::__strip_ansi "$text" \
    | tr -d '\000-\010\013\014\016-\037' \
    | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g' -e 's/"/\&quot;/g' -e "s/'/\&apos;/g"
}

# Format S.mmm seconds with a literal decimal point, avoiding locale-dependent
# output and an external calculation for each testcase.
_BASHUNIT_REPORTS_MS_TO_S_OUT=""
function bashunit::reports::__ms_to_s() {
  local ms="${1:-0}"
  case "$ms" in
    '' | *[!0-9]*) ms=0 ;;
  esac
  _BASHUNIT_REPORTS_MS_TO_S_OUT="$((ms / 1000)).$(printf '%03d' "$((ms % 1000))")"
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
    _BASHUNIT_REPORTS_JUNIT_REASON_OUT=" message=\"$(bashunit::reports::__xml_escape "$reason")\""
  fi
}

##
# Renders the JUnit XML report on stdout, for `--output junit`.
##
function bashunit::reports::print_junit_xml() {
  local timestamp
  timestamp=$(date '+%Y-%m-%dT%H:%M:%S')

  # Group rows by file in first-appearance order. Parallel indexed arrays
  # instead of declare -A (Bash 3.0): suite lookup is a linear scan over the
  # file count, which stays small next to the test count.
  local suite_files suite_tests suite_failures suite_skipped suite_time cases
  suite_files=()
  suite_tests=()
  suite_failures=()
  suite_skipped=()
  suite_time=()
  cases=()

  local total_tests="${#_BASHUNIT_REPORTS_TEST_NAMES[@]}"
  local total_failures=0
  local total_skipped=0
  local total_time_ms=0

  local i j s
  for i in "${!_BASHUNIT_REPORTS_TEST_NAMES[@]}"; do
    local file="${_BASHUNIT_REPORTS_TEST_FILES[$i]:-}"
    local name="${_BASHUNIT_REPORTS_TEST_NAMES[$i]:-}"
    local status="${_BASHUNIT_REPORTS_TEST_STATUSES[$i]:-}"
    local duration_ms="${_BASHUNIT_REPORTS_TEST_DURATIONS[$i]:-0}"
    local failure_message="${_BASHUNIT_REPORTS_TEST_FAILURES[$i]:-}"
    local test_output="${_BASHUNIT_REPORTS_TEST_OUTPUTS[$i]:-}"
    case "$duration_ms" in '' | *[!0-9]*) duration_ms=0 ;; esac

    s=-1
    for j in ${suite_files[@]+"${!suite_files[@]}"}; do
      if [ "${suite_files[$j]}" = "$file" ]; then
        s=$j
        break
      fi
    done
    if [ "$s" -eq -1 ]; then
      s=${#suite_files[@]}
      suite_files[s]="$file"
      suite_tests[s]=0
      suite_failures[s]=0
      suite_skipped[s]=0
      suite_time[s]=0
      cases[s]=""
    fi

    suite_tests[s]=$((suite_tests[s] + 1))
    suite_time[s]=$((suite_time[s] + duration_ms))
    total_time_ms=$((total_time_ms + duration_ms))

    local test_time escaped_name classname
    bashunit::reports::__ms_to_s "$duration_ms"
    test_time=$_BASHUNIT_REPORTS_MS_TO_S_OUT
    escaped_name=$(bashunit::reports::__xml_escape "$name")
    bashunit::reports::__junit_classname "$file"
    classname=$_BASHUNIT_REPORTS_CLASSNAME_OUT
    # The path-derived attributes need escaping too: a path holding `"` closes
    # the attribute early and the document stops parsing, and `&`/`<` break it
    # the same way. The name and the message above have always been escaped.
    classname=$(bashunit::reports::__xml_escape "$classname")
    local escaped_file
    escaped_file=$(bashunit::reports::__xml_escape "$file")

    local case_xml="    <testcase classname=\"$classname\" name=\"$escaped_name\"
        file=\"$escaped_file\" time=\"$test_time\">
"

    if [ "$status" = "failed" ]; then
      suite_failures[s]=$((suite_failures[s] + 1))
      total_failures=$((total_failures + 1))
      local escaped_message headline
      escaped_message=$(bashunit::reports::__xml_escape "$failure_message")
      bashunit::reports::__failure_headline_to_slot "$(bashunit::reports::__strip_ansi "$failure_message")"
      headline=$(bashunit::reports::__xml_escape "$_BASHUNIT_REPORTS_HEADLINE_OUT")
      case_xml="$case_xml      <failure message=\"$headline\" type=\"AssertionFailed\">$escaped_message</failure>
"
    elif [ "$status" = "flaky" ]; then
      # Jenkins and GitLab render flakyFailure natively, and it does not count
      # towards failures="" -- which is the point: the test passed.
      local escaped_flaky
      escaped_flaky=$(bashunit::reports::__xml_escape "$failure_message")
      case_xml="$case_xml      <flakyFailure message=\"Test passed after ${_BASHUNIT_REPORTS_TEST_RETRIES[$i]:-0} \
retries\">$escaped_flaky</flakyFailure>
"
    elif bashunit::reports::__junit_skip_reason_to_slot "$status" "$failure_message"; then
      suite_skipped[s]=$((suite_skipped[s] + 1))
      total_skipped=$((total_skipped + 1))
      case_xml="$case_xml      <skipped$_BASHUNIT_REPORTS_JUNIT_REASON_OUT/>
"
    fi

    if [ -n "$test_output" ]; then
      local escaped_output
      escaped_output=$(bashunit::reports::__xml_escape "$test_output")
      case_xml="$case_xml      <system-out>$escaped_output</system-out>
"
    fi

    cases[s]="${cases[s]}$case_xml    </testcase>
"
  done

  local total_time
  bashunit::reports::__ms_to_s "$total_time_ms"
  total_time=$_BASHUNIT_REPORTS_MS_TO_S_OUT

  {
    echo "<?xml version=\"1.0\" encoding=\"UTF-8\"?>"
    echo "<testsuites name=\"bashunit\" tests=\"$total_tests\" failures=\"$total_failures\"" \
      "skipped=\"$total_skipped\" errors=\"0\" time=\"$total_time\">"

    for s in ${suite_files[@]+"${!suite_files[@]}"}; do
      local suite_time_s
      bashunit::reports::__ms_to_s "${suite_time[$s]}"
      suite_time_s=$_BASHUNIT_REPORTS_MS_TO_S_OUT
      local escaped_suite
      escaped_suite=$(bashunit::reports::__xml_escape "${suite_files[$s]}")
      echo "  <testsuite name=\"$escaped_suite\" tests=\"${suite_tests[$s]}\"" \
        "failures=\"${suite_failures[$s]}\" skipped=\"${suite_skipped[$s]}\" errors=\"0\"" \
        "time=\"$suite_time_s\" timestamp=\"$timestamp\">"
      printf '%s' "${cases[$s]}"
      echo "  </testsuite>"
    done

    echo "</testsuites>"
  }
}
