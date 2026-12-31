#!/usr/bin/env bash

# The list is only for the message, so a name that is no setting would send the reader to one
# that does not exist.
function test_every_unprefixed_name_has_a_setting() {
  local name missing=""
  for name in $_BASHUNIT_UNPREFIXED_NAMES; do
    grep -q "^: \"\${BASHUNIT_$name:=" src/config/env.sh || missing="$missing $name"
  done

  assert_not_empty "$_BASHUNIT_UNPREFIXED_NAMES"
  assert_empty "$missing"
}

function test_no_setting_takes_its_value_from_a_name_without_the_prefix() {
  assert_empty "$(grep -nE '^: "\$\{BASHUNIT_[A-Z_]+:=\$\{' src/config/env.sh)"
}

function test_a_deprecated_form_is_named_with_the_new_one_on_stderr() {
  assert_contains "Deprecated: the old form. Use the new one instead." \
    "$(bashunit::env::warn_deprecated "the old form" "the new one" 2>&1)"
  assert_empty "$(bashunit::env::warn_deprecated "the old form" "the new one" 2>/dev/null)"
}

function test_the_warning_about_a_deprecated_form_can_be_switched_off() {
  export BASHUNIT_NO_DEPRECATION_WARNINGS=true

  assert_empty "$(bashunit::env::warn_deprecated "the old form" "the new one" 2>&1)"
}
