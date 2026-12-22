#!/usr/bin/env bash

# Machine-readable JSON report writer.

_BASHUNIT_REPORTS_JSON_ESCAPE_OUT=""

function bashunit::reports::__json_escape_line_to_slot() {
  local text="$1"
  # Backslash first so escapes added below are not doubled.
  text="${text//\\/\\\\}"
  text="${text//\"/\\\"}"
  text="${text//$'\t'/\\t}"
  _BASHUNIT_REPORTS_JSON_ESCAPE_OUT="${text//$'\r'/\\r}"
}

function bashunit::reports::__json_escape_to_slot() {
  local text="$1"
  local preserve_controls="${2:-false}"
  if [ "$preserve_controls" = false ]; then
    case "$text" in
    *[[:cntrl:]]*) text=$(bashunit::reports::__strip_ansi "$text" | tr -d '\000-\010\013\014\016-\037') ;;
    esac
  fi
  case "$text" in
  *$'\n'*)
    # Line by line, because on Bash 3 replacing in a long text takes minutes.
    local line count=0 lines
    lines=()
    while IFS= read -r line; do
      bashunit::reports::__json_escape_line_to_slot "$line"
      lines[count]="${lines[0]+\\n}$_BASHUNIT_REPORTS_JSON_ESCAPE_OUT"
      count=$((count + 1))
    done <<EOF
$text
EOF
    local IFS=
    text="${lines[*]}"
    ;;
  *)
    bashunit::reports::__json_escape_line_to_slot "$text"
    text=$_BASHUNIT_REPORTS_JSON_ESCAPE_OUT
    ;;
  esac
  if [ "$preserve_controls" = true ]; then
    case "$text" in
    *[[:cntrl:]]*)
      local escaped="" character
      while [ -n "$text" ]; do
        character="${text%"${text#?}"}"
        text="${text#?}"
        case "$character" in
        [[:cntrl:]]) character=$(printf '\\u%04x' "'$character") ;;
        esac
        escaped="$escaped$character"
      done
      text="$escaped"
      ;;
    esac
  fi
  _BASHUNIT_REPORTS_JSON_ESCAPE_OUT="$text"
}

function bashunit::reports::__json_escape() {
  bashunit::reports::__json_escape_to_slot "$1"
  printf '%s' "$_BASHUNIT_REPORTS_JSON_ESCAPE_OUT"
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
    duration_total=$((duration_total + ${_BASHUNIT_REPORTS_TEST_DURATIONS[$i]:-0}))
    case "${_BASHUNIT_REPORTS_TEST_STATUSES[$i]:-}" in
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
  if [ "$total" -eq 0 ]; then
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
      test_function="${_BASHUNIT_REPORTS_TEST_FUNCTIONS[$i]:-}"
      bashunit::helper::test_id_to_slot "${_BASHUNIT_REPORTS_TEST_FILES[$i]:-}" "$test_function"
      bashunit::reports::__json_escape_to_slot "$_BASHUNIT_HELPER_TEST_ID_OUT" true
      id="$_BASHUNIT_REPORTS_JSON_ESCAPE_OUT"
      bashunit::reports::__json_escape_to_slot "${_BASHUNIT_REPORTS_TEST_FILES[$i]:-}"
      file="$_BASHUNIT_REPORTS_JSON_ESCAPE_OUT"
      bashunit::reports::__json_escape_to_slot "${_BASHUNIT_REPORTS_TEST_NAMES[$i]:-}"
      name="$_BASHUNIT_REPORTS_JSON_ESCAPE_OUT"
      status="${_BASHUNIT_REPORTS_TEST_STATUSES[$i]:-}"
      duration="${_BASHUNIT_REPORTS_TEST_DURATIONS[$i]:-0}"
      bashunit::reports::__json_escape_to_slot "${_BASHUNIT_REPORTS_TEST_FAILURES[$i]:-}"
      message="$_BASHUNIT_REPORTS_JSON_ESCAPE_OUT"
      sep=","
      [ "$seq" -eq "$((total - 1))" ] && sep=""
      printf '    { "file": "%s", "name": "%s", "status": "%s", "duration_ms": %d,' \
        "$file" "$name" "$status" "$duration"
      if [ -n "$test_function" ]; then
        printf ' "id": "%s",' "$id"
      fi
      local failure_line="${_BASHUNIT_REPORTS_TEST_FAILURE_LINES[$i]:-}"
      if [ "$status" = failed ] && [ -n "$failure_line" ]; then
        bashunit::reports::__json_escape_to_slot "${_BASHUNIT_REPORTS_TEST_FILES[$i]:-}" true
        printf ' "failure_location": { "file": "%s", "line": %d },' \
          "$_BASHUNIT_REPORTS_JSON_ESCAPE_OUT" "$failure_line"
      else
        printf ' "failure_location": null,'
      fi
      printf ' "retries": %d, "message": "%s" }%s\n' \
        "${_BASHUNIT_REPORTS_TEST_RETRIES[$i]:-0}" "$message" "$sep"
      seq=$((seq + 1))
    done
    printf '  ]\n'
    printf '}\n'
  }
}
