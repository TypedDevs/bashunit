#!/usr/bin/env bash
set -euo pipefail

# Without jq, a JSON assertion skips the test. The line has to name the test and not the
# function of bashunit that skips it.

function set_up_before_script() {
  BASHUNIT_BIN="$(pwd)/bashunit"
}

function set_up() {
  WORKDIR="$(bashunit::temp_dir)"
  cat >"$WORKDIR/without-jq.sh" <<'ENV'
function bashunit::dependencies::has() {
  [ "$1" != jq ] && builtin type -P "$1" >/dev/null
}
ENV
}

function _run_without_jq() { # $1 = test file
  (cd "$WORKDIR" && "$BASHUNIT_BIN" --no-parallel --env ./without-jq.sh "$1" 2>&1 | strip_ansi) || true
}

function test_a_skipped_json_test_is_named_after_the_test() {
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' 'function test_user_has_a_name() { assert_json_key_exists ".name" "{\"name\":\"x\"}"; }'
  } >"$WORKDIR/j_test.sh"

  local output
  output="$(_run_without_jq j_test.sh)"

  assert_contains "User has a name" "$output"
  assert_not_contains "require jq" "$output"
}

function test_two_skipped_json_tests_keep_their_own_names() {
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' 'function test_alpha_case() { assert_json_key_exists ".a" "{\"a\":1}"; }'
    printf '%s\n' 'function test_beta_case() { assert_json_key_not_exists ".b" "{\"a\":1}"; }'
  } >"$WORKDIR/k_test.sh"

  local output
  output="$(_run_without_jq k_test.sh)"

  assert_contains "Alpha case" "$output"
  assert_contains "Beta case" "$output"
}

function test_a_missing_jq_skips_rather_than_fails() {
  {
    printf '%s\n' '#!/usr/bin/env bash'
    printf '%s\n' 'function test_gamma_case() { assert_json_key_exists ".a" "{\"a\":1}"; }'
  } >"$WORKDIR/m_test.sh"

  local output
  output="$(_run_without_jq m_test.sh)"

  assert_contains "1 skipped" "$output"
  assert_not_contains "failed" "$output"
}
