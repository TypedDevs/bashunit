#!/usr/bin/env bash

# _BASHUNIT_DEPRECATED_ALIASES is written by hand, because asking Bash for the names would fork
# at each start. These tests compare it with env.sh.

# The names that env.sh reads without the prefix: `: "${BASHUNIT_X:=${X:=...}}"`.
function bashunit::test::aliases_declared_in_env_sh() {
  grep -oE '^: "\$\{BASHUNIT_[A-Z0-9_]+:=\$\{[A-Z0-9_]+:=' src/config/env.sh |
    sed -E 's/^: "\$\{BASHUNIT_[A-Z0-9_]+:=\$\{([A-Z0-9_]+):=$/\1/' |
    sort
}

function bashunit::test::aliases_listed_in_the_constant() {
  # shellcheck disable=SC2086 # One word for each name.
  printf '%s\n' $_BASHUNIT_DEPRECATED_ALIASES | sort
}

function test_the_alias_list_matches_the_declarations_in_env_sh() {
  local declared listed
  declared=$(bashunit::test::aliases_declared_in_env_sh)
  listed=$(bashunit::test::aliases_listed_in_the_constant)

  assert_same "$declared" "$listed"
}

function test_the_alias_list_is_not_empty() {
  assert_not_empty "$_BASHUNIT_DEPRECATED_ALIASES"
}

function test_warning_names_the_variable_and_its_replacement() {
  local output
  output=$(bashunit::env::warn_deprecated "the unprefixed \`VERBOSE\`" "\`BASHUNIT_VERBOSE\`" 2>&1)

  assert_contains "VERBOSE" "$output"
  assert_contains "BASHUNIT_VERBOSE" "$output"
  assert_contains "Deprecated" "$output"
}

function test_warnings_can_be_silenced() {
  local output
  output=$(BASHUNIT_NO_DEPRECATION_WARNINGS=true \
    bashunit::env::warn_deprecated "anything" "anything else" 2>&1)

  assert_empty "$output"
}

# stdout carries reports (TAP, JSON); a warning there would corrupt them.
function test_warning_goes_to_stderr_not_stdout() {
  local on_stdout
  on_stdout=$(bashunit::env::warn_deprecated "the unprefixed \`VERBOSE\`" "\`BASHUNIT_VERBOSE\`" 2>/dev/null)

  assert_empty "$on_stdout"
}
