#!/usr/bin/env bash

# GitHub Actions workflow-commands log writer.

function bashunit::reports::__gha_encode() {
  local text="$1"
  text=$(bashunit::reports::__strip_ansi "$text")
  [ "$_BASHUNIT_BASH_READ_JOINS_LINES" = false ] || local LC_ALL=C
  # Line by line, because on Bash 3 replacing in a long text takes minutes.
  local line separator=""
  while IFS= read -r line; do
    # Encode % before adding escape sequences. Bash 3.0 needs [%] after // because
    # a bare % is the anchor-to-end syntax rather than a literal pattern.
    line="${line//[%]/%25}"
    printf '%s' "$separator${line//$'\r'/%0D}"
    separator=%0A
  done <<EOF
$text
EOF
}

# Properties also reserve commas, colons and equals signs. Build on the message
# encoder so percent encoding precedes injected %3A and %2C sequences.
function bashunit::reports::__gha_encode_property() {
  local text
  text=$(bashunit::reports::__gha_encode "$1")
  text="${text//:/%3A}"
  text="${text//,/%2C}"
  printf '%s' "$text"
}

# Echoes GitHub Actions workflow-command annotations to stdout.
# Arguments: $1 - "failed-only" to emit just errors (default: all reportable).
function bashunit::reports::print_gha_annotations() {
  local only="${1:-all}"

  local i write_status=0
  for i in "${!_BASHUNIT_REPORTS_TEST_NAMES[@]}"; do
    local file="${_BASHUNIT_REPORTS_TEST_FILES[$i]}"
    local name="${_BASHUNIT_REPORTS_TEST_NAMES[$i]}"
    local status="${_BASHUNIT_REPORTS_TEST_STATUSES[$i]}"
    local failure_message="${_BASHUNIT_REPORTS_TEST_FAILURES[$i]}"
    local line="${_BASHUNIT_REPORTS_TEST_LINES[$i]}"
    local level="" message=""

    case "$status" in
      failed)
        level="error"
        message="$failure_message"
        ;;
      risky)
        level="warning"
        message="Test has no assertions (risky)"
        ;;
      flaky)
        level="warning"
        message="Test passed only on retry ${_BASHUNIT_REPORTS_TEST_RETRIES[$i]}: $failure_message"
        ;;
      incomplete)
        level="notice"
        message="Test incomplete"
        ;;
      *)
        continue
        ;;
    esac

    if [ "$only" = "failed-only" ] && [ "$status" != "failed" ]; then
      continue
    fi

    # `line` is an integer this file produced, so it needs no encoding; `file`
    # and `name` are user-supplied and do.
    local location="file=$(bashunit::reports::__gha_encode_property "$file")"
    if [ -n "$line" ]; then
      location="${location},line=${line}"
    fi

    local encoded_message encoded_name
    encoded_message=$(bashunit::reports::__gha_encode "$message")
    encoded_name=$(bashunit::reports::__gha_encode_property "$name")
    echo "::${level} ${location},title=${encoded_name}::${encoded_message}" || write_status=1
  done
  return "$write_status"
}

function bashunit::reports::generate_gha_log() {
  local output_file="$1"

  bashunit::reports::print_gha_annotations all >"$output_file"
}
