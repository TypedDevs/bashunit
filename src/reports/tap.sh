#!/usr/bin/env bash

# TAP version 13 report writer.

_BASHUNIT_REPORTS_TAP_NAME_OUT=""

# Escape # in TAP descriptions so titles cannot introduce SKIP or TODO.
# Escape backslashes first to avoid re-escaping the sequences added here.
function bashunit::reports::__tap_name_to_slot() {
  local text="$1"
  text="${text//$'\r'/ }"
  text="${text//$'\n'/ }"
  text="${text//\\/\\\\}"
  # `[#]`, not `#`: Bash 3.0 reads the `#` right after `//` as the
  # anchor-to-start syntax with an empty pattern and prepends the replacement
  # instead of substituting. A bracket expression means the same thing to every
  # supported Bash -- verified on 3.0, 3.2, 4.4 and 5.
  _BASHUNIT_REPORTS_TAP_NAME_OUT="${text//[#]/\\#}"
}

# Prints a text in YAML that keeps its lines, without colors and the control characters that
# YAML refuses. Perl, which reads TAP for prove, only knows a part of YAML: no "|-", and no
# block with a first line that is indented or with a line that has no indentation.
# Arguments: $1 - key, $2 - text, $3 - for the text of a failed assertion, the name of the
#            test: it stands above, and the text has it once more, and four spaces to indent
function bashunit::reports::__print_tap_text() {
  [ -n "$2" ] || return 0
  printf '%s\n' "$2" | _BASHUNIT_TAP_KEY="$1" _BASHUNIT_TAP_NAME="${3-}" bashunit::dependencies::run env LC_ALL=C awk '
    # In short pieces, because each match copies the rest.
    function print_escaped(line,   start, piece) {
      for (start = 1; start <= length(line); start += 1000) {
        piece = substr(line, start, 1000)
        while (match(piece, /[\\"\t]/)) {
          printf "%s%s", substr(piece, 1, RSTART - 1), escaped[substr(piece, RSTART, 1)]
          piece = substr(piece, RSTART + 1)
        }
        printf "%s", piece
      }
    }
    BEGIN {
      heading = "✗ Failed: "
      name = ENVIRON["_BASHUNIT_TAP_NAME"]
      escaped["\\"] = "\\\\"; escaped["\""] = "\\\""; escaped["\t"] = "\\t"
    }
    {
      gsub(/\033\[[0-9;]*[a-zA-Z]/, "")
      gsub(/[\001-\010\013-\037\177]/, "")
      # Control characters with two bytes, and two more line ends.
      gsub(/\302[\200-\237]/, "")
      gsub(/\342\200[\250\251]/, " ")
      if (name != "" && index($0, heading) == 1) {
        # Below an error or another failure, the name tells where the next one starts.
        if (NR > 1) { below = 1 } else { $0 = substr($0, length(heading) + 1) }
        if ($0 == name) { next }
      } else if (name != "" && !below) {
        sub(/^    /, "")
      }
      if (!started) {
        if ($0 == "") { next }
        started = 1
        quoted = $0 ~ /^[ \t]/
        printf "  %s: %s", ENVIRON["_BASHUNIT_TAP_KEY"], quoted ? "\"" : "|\n"
      } else if (quoted) {
        printf "\\n"
      }
      if (quoted) { print_escaped($0) } else { print "    " $0 }
    }
    END { if (quoted) { print "\"" } }
  '
}

# Prints the result of one test: "ok" when it passed, "not ok" and why when it failed.
# Arguments: $1 - its index in the arrays of the reports
function bashunit::reports::print_tap_result() {
  local name=${_BASHUNIT_REPORTS_TEST_NAMES[$1]} reason=${_BASHUNIT_REPORTS_TEST_FAILURES[$1]}
  local directive=""
  bashunit::reports::__tap_name_to_slot "$name"

  case "${_BASHUNIT_REPORTS_TEST_STATUSES[$1]}" in
  failed)
    printf 'not ok %d - %s\n  ---\n' "$(($1 + 1))" "$_BASHUNIT_REPORTS_TAP_NAME_OUT"
    bashunit::reports::__print_tap_text message "$reason" "$name"
    bashunit::reports::__print_tap_text output "${_BASHUNIT_REPORTS_TEST_OUTPUTS[$1]}"
    printf '  ...\n'
    return 0
    ;;
  skipped) directive=" # SKIP${reason:+ $reason}" ;;
  risky) directive=" # SKIP risky (no assertions)" ;;
  incomplete) directive=" # TODO${reason:+ $reason}" ;;
  # `ok` because it passed; the TODO directive is how TAP consumers mark a
  # result that needs attention without failing the run.
  flaky) directive=" # TODO flaky (retried ${_BASHUNIT_REPORTS_TEST_RETRIES[$1]}/${BASHUNIT_RETRY:-0})" ;;
  esac
  printf 'ok %d - %s%s\n' "$(($1 + 1))" "$_BASHUNIT_REPORTS_TAP_NAME_OUT" "${directive//$'\n'/ }"
}

# Arguments: $1 - output file
function bashunit::reports::generate_report_tap() {
  bashunit::reports::print_report_tap >"$1"
}

##
# Prints results in TAP version 13 format (https://testanything.org).
##
function bashunit::reports::print_report_tap() {
  local i total="${#_BASHUNIT_REPORTS_TEST_NAMES[@]}" status=0

  printf 'TAP version 13\n'
  echo "1..$total" || status=1
  for ((i = 0; i < total; i++)); do
    bashunit::reports::print_tap_result "$i"
  done
  return "$status"
}
