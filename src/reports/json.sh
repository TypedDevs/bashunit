#!/usr/bin/env bash

# Machine-readable JSON report writer.

_BASHUNIT_REPORTS_JSON_ESCAPE_OUT=""

# Arguments: $1 - text, $2 - true to keep control characters, as \u001b
function bashunit::reports::__json_escape_to_slot() {
  local text="$1"
  case "$text" in
  *[[:cntrl:]]*)
    [ "${2:-false}" = true ] ||
      text=$(bashunit::reports::__strip_ansi "$text" |
        bashunit::dependencies::run env LC_ALL=C tr -d '\000-\010\013\014\016-\037')
    ;;
  *)
    if [ "${#text}" -lt 500 ]; then
      # Backslash first so the escape added below is not doubled.
      text="${text//\\/\\\\}"
      _BASHUNIT_REPORTS_JSON_ESCAPE_OUT="${text//\"/\\\"}"
      return 0
    fi
    ;;
  esac
  # In a long text, Bash 3 takes minutes to replace what needs it. awk works in pieces, and
  # without gsub, because awks differ in what a backslash means there. With BINMODE, the one
  # of Git Bash keeps the \r of a line end.
  _BASHUNIT_REPORTS_JSON_ESCAPE_OUT=$(printf '%s_\n' "$text" |
    bashunit::dependencies::run env LC_ALL=C awk -v BINMODE=3 -v controls="${2:-false}" '
    BEGIN {
      for (i = 1; i < 32; i++) code[sprintf("%c", i)] = sprintf("\\u%04x", i)
      code["\177"] = controls == "true" ? "\\u007f" : "\177"
      code["\t"] = "\\t"
      code["\r"] = "\\r"
      code["\""] = "\\\""
      code["\\"] = "\\\\"
    }
    {
      if (NR > 1) printf "%s", "\\n"
      for (start = 1; start <= length($0); start += 1000) {
        rest = substr($0, start, 1000)
        while (match(rest, /["\\\001-\037\177]/)) {
          printf "%s%s", substr(rest, 1, RSTART - 1), code[substr(rest, RSTART, 1)]
          rest = substr(rest, RSTART + 1)
        }
        printf "%s", rest
      }
    }')
  _BASHUNIT_REPORTS_JSON_ESCAPE_OUT=${_BASHUNIT_REPORTS_JSON_ESCAPE_OUT%_}
}

function bashunit::reports::__json_escape() {
  bashunit::reports::__json_escape_to_slot "$1"
  printf '%s' "$_BASHUNIT_REPORTS_JSON_ESCAPE_OUT"
}

# Writes a value that leave_compared_values has kept into the slot.
# Arguments: $1 - its file
function bashunit::reports::__json_compared_to_slot() {
  local value
  value=$(<"$1")
  bashunit::reports::valid_text_to_slot "${value%_}"
  bashunit::reports::__json_escape_to_slot "$_BASHUNIT_REPORTS_VALID_TEXT_OUT" true
}

##
# Writes the JSON report to the given file.
# Arguments: $1 - output file
##
function bashunit::reports::generate_report_json() {
  bashunit::reports::print_report_json "${2:-0}" >"$1"
}

##
# Renders the JSON report on stdout, for `--output json`.
##
function bashunit::reports::print_report_json() {
  local total="${#_BASHUNIT_REPORTS_TEST_NAMES[@]}"

  local passed=0 failed=0 skipped=0 incomplete=0 flaky=0 duration_total=0
  local i
  for i in "${!_BASHUNIT_REPORTS_TEST_NAMES[@]}"; do
    duration_total=$((duration_total + ${_BASHUNIT_REPORTS_TEST_DURATIONS[$i]}))
    case "${_BASHUNIT_REPORTS_TEST_STATUSES[$i]}" in
    failed) failed=$((failed + 1)) ;;
    skipped) skipped=$((skipped + 1)) ;;
    incomplete) incomplete=$((incomplete + 1)) ;;
    # Flaky is counted twice on purpose: it passed, so it belongs in passed, and
    # the separate tally is what makes it triageable.
    flaky)
      flaky=$((flaky + 1))
      passed=$((passed + 1))
      ;;
    # snapshot and risky ran without failing, so they count as passed here; the
    # per-test "status" field below preserves the exact category.
    *) passed=$((passed + 1)) ;;
    esac
  done

  local outcome=passed
  if [ "$total" -eq 0 ] && [ "$_BASHUNIT_REPORTS_INCOMPLETE" = false ]; then
    outcome=no_tests_selected
  elif [ "$failed" -gt 0 ] || [ "${1:-0}" -ne 0 ]; then
    outcome=tests_failed
  fi

  {
    printf '{\n'
    printf '  "outcome": "%s",\n' "$outcome"
    printf '  "summary": { "total": %d, "passed": %d, "failed": %d,' \
      "$total" "$passed" "$failed"
    printf ' "skipped": %d, "incomplete": %d, "flaky": %d, "duration_ms": %d },\n' \
      "$skipped" "$incomplete" "$flaky" "$duration_total"
    printf '  "tests": [\n'
    local seq=0
    for i in "${!_BASHUNIT_REPORTS_TEST_NAMES[@]}"; do
      local file name status duration message sep test_function id
      test_function="${_BASHUNIT_REPORTS_TEST_FUNCTIONS[$i]}"
      bashunit::helper::test_id_to_slot "${_BASHUNIT_REPORTS_TEST_FILES[$i]}" "$test_function"
      bashunit::reports::__json_escape_to_slot "$_BASHUNIT_HELPER_TEST_ID_OUT" true
      id="$_BASHUNIT_REPORTS_JSON_ESCAPE_OUT"
      bashunit::reports::__json_escape_to_slot "${_BASHUNIT_REPORTS_TEST_FILES[$i]}"
      file="$_BASHUNIT_REPORTS_JSON_ESCAPE_OUT"
      bashunit::reports::__json_escape_to_slot "${_BASHUNIT_REPORTS_TEST_NAMES[$i]}"
      name="$_BASHUNIT_REPORTS_JSON_ESCAPE_OUT"
      status="${_BASHUNIT_REPORTS_TEST_STATUSES[$i]}"
      duration="${_BASHUNIT_REPORTS_TEST_DURATIONS[$i]}"
      bashunit::reports::__json_escape_to_slot "${_BASHUNIT_REPORTS_TEST_FAILURES[$i]}"
      message="$_BASHUNIT_REPORTS_JSON_ESCAPE_OUT"
      sep=","
      [ "$seq" -eq "$((total - 1))" ] && sep=""
      printf '    { "file": "%s", "name": "%s", "status": "%s", "duration_ms": %d,' \
        "$file" "$name" "$status" "$duration"
      if [ -n "$test_function" ]; then
        printf ' "id": "%s",' "$id"
      fi
      local failure_line="${_BASHUNIT_REPORTS_TEST_FAILURE_LINES[$i]}"
      if [ "$status" = failed ] && [ -n "$failure_line" ]; then
        bashunit::reports::__json_escape_to_slot "${_BASHUNIT_REPORTS_TEST_FILES[$i]}" true
        printf ' "failure_location": { "file": "%s", "line": %d },' \
          "$_BASHUNIT_REPORTS_JSON_ESCAPE_OUT" "$failure_line"
      else
        printf ' "failure_location": null,'
      fi
      local compared="${_BASHUNIT_REPORTS_TEST_COMPARED[$i]}"
      if [ -n "$compared" ]; then
        bashunit::reports::__json_compared_to_slot "$compared.expected"
        printf ' "expected": "%s",' "$_BASHUNIT_REPORTS_JSON_ESCAPE_OUT"
        bashunit::reports::__json_compared_to_slot "$compared.actual"
        printf ' "actual": "%s",' "$_BASHUNIT_REPORTS_JSON_ESCAPE_OUT"
      fi
      printf ' "retries": %d, "message": "%s" }%s\n' \
        "${_BASHUNIT_REPORTS_TEST_RETRIES[$i]}" "$message" "$sep"
      seq=$((seq + 1))
    done
    printf '  ]\n'
    echo '}'
  }
}
