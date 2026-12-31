#!/usr/bin/env bash

# A message that says what to run has to name something that exists. So each name with
# `bashunit::` in a text that is printed has to be a function of src/.

function set_up_before_script() {
  ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
}

# The names in double quotes, outside of comments. Not only on the line that prints: a call of
# fail_with can go on in the next one.
function _advised_identifiers() { # $1 = dir to scan
  "$GREP" -rhE '^[^#]*"[^"]*bashunit::[a-z0-9_:]+' "$1" |
    "$GREP" -oE 'bashunit::[a-z0-9_:]+' | sort -u
}

# Not every definition has the word `function`, and those for one version of Bash are indented.
function _undefined_advised_identifiers() { # $1 = dir to scan
  local fn
  while IFS= read -r fn; do
    [ -z "$fn" ] && continue
    if ! "$GREP" -rqE "^(  )?(function )?${fn}\(\)" "$1"; then
      printf '%s\n' "$fn"
    fi
  done <<EOF
$(_advised_identifiers "$1")
EOF
}

function test_every_helper_named_in_a_printed_message_exists() {
  local undefined
  undefined=$(_undefined_advised_identifiers "$ROOT_DIR/src")

  assert_empty "$undefined"
}

# src/ has no such name, so this shows that the scan can fail.
function test_the_scan_flags_a_message_naming_a_helper_that_does_not_exist() {
  local dir
  dir="$(bashunit::temp_dir)"
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' 'function bashunit::probe::real() { :; }'
    printf '%s\n' 'function bashunit::probe::advise() {'
    printf '%s\n' '  printf "call it first with %s\\n" "bashunit::probe::gone"'
    printf '%s\n' '}'
  } >"$dir/probe.sh"

  assert_same "bashunit::probe::gone" "$(_undefined_advised_identifiers "$dir")"
}

function test_the_scan_ignores_a_message_naming_a_helper_that_exists() {
  local dir
  dir="$(bashunit::temp_dir)"
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' 'function bashunit::probe::real() { :; }'
    printf '%s\n' 'function bashunit::probe::advise() {'
    printf '%s\n' '  printf "call it first with %s\\n" "bashunit::probe::real"'
    printf '%s\n' '}'
  } >"$dir/probe.sh"

  assert_empty "$(_undefined_advised_identifiers "$dir")"
}

function test_the_scan_ignores_a_helper_named_only_in_a_comment() {
  local dir
  dir="$(bashunit::temp_dir)"
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' '# See bashunit::probe::documented_elsewhere for the rationale.'
    printf '%s\n' 'function bashunit::probe::real() { :; }'
  } >"$dir/probe.sh"

  assert_empty "$(_undefined_advised_identifiers "$dir")"
}

function test_the_scan_reaches_advice_on_a_continuation_line() {
  local dir
  dir="$(bashunit::temp_dir)"
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' 'function bashunit::probe::advise() {'
    # In double quotes, or ShellCheck takes the backslash for an escape (SC1003).
    printf '%s\n' "  bashunit::assert::fail_with \"\" \"\$1\" \\"
    printf '%s\n' '    "was never registered; call it first with" "bashunit::probe::gone"'
    printf '%s\n' '}'
  } >"$dir/probe.sh"

  assert_same "bashunit::probe::gone" "$(_undefined_advised_identifiers "$dir")"
}

function test_the_scan_keeps_digits_in_a_helper_name() {
  local dir
  dir="$(bashunit::temp_dir)"
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' 'function bashunit::probe::decode_base64() { :; }'
    printf '%s\n' 'function bashunit::probe::advise() {'
    printf '%s\n' '  printf "use %s\\n" "bashunit::probe::decode_base64"'
    printf '%s\n' '}'
  } >"$dir/probe.sh"

  assert_empty "$(_undefined_advised_identifiers "$dir")"
}

function test_the_scan_accepts_a_definition_without_the_function_keyword() {
  local dir
  dir="$(bashunit::temp_dir)"
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' 'bashunit::probe::bare() { :; }'
    printf '%s\n' 'function bashunit::probe::advise() {'
    printf '%s\n' '  printf "use %s\\n" "bashunit::probe::bare"'
    printf '%s\n' '}'
  } >"$dir/probe.sh"

  assert_empty "$(_undefined_advised_identifiers "$dir")"
}
