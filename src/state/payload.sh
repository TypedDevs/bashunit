#!/usr/bin/env bash

# Encoding the per-test result payload a capture subshell hands back, plus the base64 capability probe.

# Cache base64 -w flag support (Alpine needs -w 0, macOS does not support -w).
# Scrape `base64 --help` once and match with a shell `case` instead of piping
# into a `grep` fork — same detection, one fewer fork per cold start.
# Its path is the first line, because a test can change PATH.
_bashunit_base64_help="$(if builtin type -P base64; then base64 --help 2>&1; fi || true)"
_BASHUNIT_BASE64=${_bashunit_base64_help%%$'\n'*}
case "${_bashunit_base64_help#"$_BASHUNIT_BASE64"}" in
*-w*) _BASHUNIT_BASE64_WRAP_FLAG=true ;;
*) _BASHUNIT_BASE64_WRAP_FLAG=false ;;
esac
unset _bashunit_base64_help

# Wire sentinel for an empty base64 payload. base64 of "" is "", which gets lost
# in line parsing, so encode_base64 emits this token and both decode sites map it
# back to "". Single source of truth keeps the encode (helpers.sh) and decode
# (helpers.sh, runner/payload.sh) sides byte-identical.
_BASHUNIT_BASE64_EMPTY_SENTINEL="_BASHUNIT_EMPTY_"

# base64-encodes a field, writing the result into _BASHUNIT_STATE_ENCODED_OUT.
# Empty values (the common case for title/hook message, and output on a passing
# test) encode to an empty field with no base64 fork. base64 of "" is ""
# anyway, so this stays wire-compatible.
_BASHUNIT_STATE_ENCODED_OUT=""

function bashunit::state::encode_field() {
  local value=$1
  if [ -z "$value" ]; then
    _BASHUNIT_STATE_ENCODED_OUT=""
    return
  fi
  if [ "$_BASHUNIT_BASE64_WRAP_FLAG" = true ]; then
    # Alpine requires the -w 0 option to avoid wrapping
    _BASHUNIT_STATE_ENCODED_OUT=$(builtin echo -n "$value" | "$_BASHUNIT_BASE64" -w 0)
  elif [ -n "$_BASHUNIT_BASE64" ]; then
    _BASHUNIT_STATE_ENCODED_OUT=$(builtin echo -n "$value" | "$_BASHUNIT_BASE64")
  else
    _BASHUNIT_STATE_ENCODED_OUT=$(bashunit::helper::encode_base64 "$value")
  fi
}


# Like encode_field for a text that can be long. A long one goes to a file of the
# run and only its name into the result, because reading a long result takes
# minutes on Bash 3. "@" is no character of base64.
# Arguments: $1 - the text, $2 - the extension of the file
function bashunit::state::encode_text() {
  local marker=$_BASHUNIT_STATE_FAILURE_MARKER
  # Not readable after a `umask` of the test.
  if [ "${#1}" -gt 4096 ] && [ -n "$marker" ] &&
    { builtin printf '%s' "$1" >"$marker.$2"; } 2>/dev/null && [ -r "$marker.$2" ]; then
    _BASHUNIT_STATE_ENCODED_OUT="@${marker##*/}.$2"
    return
  fi
  bashunit::state::encode_field "$1"
}

function bashunit::state::export_subshell_context() {
  local encoded_test_output
  local encoded_test_title
  local encoded_test_hook_message

  bashunit::state::collect_from_subshells
  bashunit::state::encode_text "$_BASHUNIT_TEST_OUTPUT" output
  encoded_test_output=$_BASHUNIT_STATE_ENCODED_OUT
  bashunit::state::encode_field "$_BASHUNIT_TEST_TITLE"
  encoded_test_title=$_BASHUNIT_STATE_ENCODED_OUT
  bashunit::state::encode_text "$_BASHUNIT_TEST_HOOK_MESSAGE" hook
  encoded_test_hook_message=$_BASHUNIT_STATE_ENCODED_OUT

  # Emit the encoded result payload with `printf` (a builtin) instead of a
  # `cat <<EOF` heredoc: this runs once per test, so avoiding the fork removes
  # one process per test. The `\`-continued string keeps the per-field layout
  # and produces the exact same single line the heredoc did.
  local payload="\
##ASSERTIONS_FAILED=$_BASHUNIT_ASSERTIONS_FAILED\
##ASSERTIONS_PASSED=$_BASHUNIT_ASSERTIONS_PASSED\
##ASSERTIONS_SKIPPED=$_BASHUNIT_ASSERTIONS_SKIPPED\
##ASSERTIONS_INCOMPLETE=$_BASHUNIT_ASSERTIONS_INCOMPLETE\
##ASSERTIONS_SNAPSHOT=$_BASHUNIT_ASSERTIONS_SNAPSHOT\
##TEST_EXIT_CODE=$_BASHUNIT_TEST_EXIT_CODE\
##TEST_HOOK_FAILURE=$_BASHUNIT_TEST_HOOK_FAILURE\
##TEST_HOOK_MESSAGE=$encoded_test_hook_message\
##TEST_TITLE=$encoded_test_title\
##TEST_OUTPUT=$encoded_test_output##"
  if [ -n "$_BASHUNIT_TEST_FAILURE_LINE" ]; then
    payload="$payload##TEST_FAILURE_LINE=$_BASHUNIT_TEST_FAILURE_LINE##"
  fi
  # The kind of reason that gives the test its status.
  local reason=$_BASHUNIT_TEST_SKIP_REASON
  [ "$_BASHUNIT_ASSERTIONS_INCOMPLETE" -eq 0 ] || reason=$_BASHUNIT_TEST_TODO_REASON
  if [ -n "$reason" ]; then
    bashunit::state::encode_text "$reason" reason
    payload="$payload##TEST_REASON=$_BASHUNIT_STATE_ENCODED_OUT##"
  fi
  builtin printf '%s\n' "$payload"
}

_BASHUNIT_STATE_COUNTS_FAILED_OUT=0
_BASHUNIT_STATE_COUNTS_PASSED_OUT=0
_BASHUNIT_STATE_COUNTS_SKIPPED_OUT=0
_BASHUNIT_STATE_COUNTS_INCOMPLETE_OUT=0
_BASHUNIT_STATE_COUNTS_SNAPSHOT_OUT=0
_BASHUNIT_STATE_COUNTS_EXIT_CODE_OUT=0

##
# Reads the counters and the exit code from the result of a test into the slots, and adds
# them to no total. The one reader of these six fields that export_subshell_context writes.
# A field that is not there is zero, and their order does not matter.
# Arguments: $1 - the line with the result
# Returns: 1 when the line is no result. This is a failed test: the exit code is 1 then,
#          and every counter zero.
##
function bashunit::state::decode_counts() {
  local line=$1 counters
  _BASHUNIT_STATE_COUNTS_FAILED_OUT=0 _BASHUNIT_STATE_COUNTS_PASSED_OUT=0
  _BASHUNIT_STATE_COUNTS_SKIPPED_OUT=0 _BASHUNIT_STATE_COUNTS_INCOMPLETE_OUT=0
  _BASHUNIT_STATE_COUNTS_SNAPSHOT_OUT=0 _BASHUNIT_STATE_COUNTS_EXIT_CODE_OUT=1

  # The texts of the test come behind the counters. On Bash 3, it takes long to search in
  # them. In front of the result, a test can have printed the one of another run.
  while :; do
    counters=${line%%"##TEST_HOOK_FAILURE="*}
    line=${line:${#counters}}
    case "$line" in *"##ASSERTIONS_FAILED="*) line=${line#"##"} ;; *) break ;; esac
  done
  case "$counters" in
  "") _BASHUNIT_STATE_COUNTS_EXIT_CODE_OUT=0 && return 0 ;;
  *"##ASSERTIONS_"*) ;;
  *) return 1 ;;
  esac

  local failed=${counters##*"##ASSERTIONS_FAILED="} passed=${counters##*"##ASSERTIONS_PASSED="}
  local skipped=${counters##*"##ASSERTIONS_SKIPPED="} incomplete=${counters##*"##ASSERTIONS_INCOMPLETE="}
  local snapshot=${counters##*"##ASSERTIONS_SNAPSHOT="} exit_code=${counters##*"##TEST_EXIT_CODE="}
  failed=${failed%%"##"*} passed=${passed%%"##"*} skipped=${skipped%%"##"*}
  incomplete=${incomplete%%"##"*} snapshot=${snapshot%%"##"*} exit_code=${exit_code%%"##"*}
  # Any other text would be a fatal error in an arithmetic expression.
  case "$failed$passed$skipped$incomplete$snapshot$exit_code" in *[!0-9]*) return 1 ;; esac

  _BASHUNIT_STATE_COUNTS_FAILED_OUT=${failed:-0} _BASHUNIT_STATE_COUNTS_PASSED_OUT=${passed:-0}
  _BASHUNIT_STATE_COUNTS_SKIPPED_OUT=${skipped:-0} _BASHUNIT_STATE_COUNTS_INCOMPLETE_OUT=${incomplete:-0}
  _BASHUNIT_STATE_COUNTS_SNAPSHOT_OUT=${snapshot:-0} _BASHUNIT_STATE_COUNTS_EXIT_CODE_OUT=${exit_code:-0}
}
