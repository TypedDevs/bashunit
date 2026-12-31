#!/usr/bin/env bash

# `watch` asks bashunit::main::option_takes_value which argument is a value and which one a
# path. The list there has to be the one of the parser of cmd_test: an option takes a value
# when its arm always consumes two words.

# `--suite` is read before the parser, in apply_suites.
function option_values_expected() {
  {
    awk '/^function bashunit::main::parse_test_([[:alpha:]_]+_option|options)\(\)/,/^}$/' src/main/test.sh
    awk '/^function bashunit::main::apply_suites\(\)/,/^}$/' src/main/test.sh
  } |
    sed 's/ | --[a-z-]*=\*//' |
    awk '
      /^function bashunit::main::parse_test_options\(\)/ { argv_loop = 1 }
      /^}$/ { argv_loop = 0 }
      /^[[:space:]]+--?[a-zA-Z][a-zA-Z0-9-]*( \| --?[a-zA-Z][a-zA-Z0-9-]*)*\)$/ {
        arm = $0
        sub(/\)$/, "", arm)
        gsub(/[[:space:]]/, "", arm)
        next
      }
      # Optional values only consume a second word inside a conditional.
      argv_loop && /^      _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2$/ { if (arm != "") print arm }
      !argv_loop && /^    _BASHUNIT_MAIN_TEST_OPTION_WORDS_OUT=2$/ { if (arm != "") print arm }
      /^      shift$/ { if (arm != "") print arm }
      /^[[:space:]]+;;$/ { arm = "" }
    ' |
    tr '|' '\n' | LC_ALL=C sort -u
}

# The options the predicate itself lists.
function option_values_declared() {
  awk '/^function bashunit::main::option_takes_value\(\)/,/^}$/' src/main/validate.sh |
    awk '/case /,/esac/' |
    grep -oE '(^|[ |])--?[a-zA-Z][a-zA-Z0-9-]*' |
    tr -d ' |' | LC_ALL=C sort -u
}

function test_the_predicate_knows_every_option_cmd_test_takes_a_value_for() {
  local missing=""
  local flag
  while IFS= read -r flag; do
    [ -z "$flag" ] && continue
    if ! bashunit::main::option_takes_value "$flag"; then
      missing="$missing $flag"
    fi
  done <<EOF
$(option_values_expected)
EOF

  assert_same "" "$missing"
}

# The other way round, or `watch` would take a path for a value.
function test_the_predicate_lists_nothing_cmd_test_does_not_take_a_value_for() {
  local expected
  expected="$(option_values_expected)"

  local stale=""
  local flag
  while IFS= read -r flag; do
    [ -z "$flag" ] && continue
    # The whole line, because `-f` is also a part of `--filter`.
    case "
$expected
" in
    *"
$flag
"*) ;;
    *) stale="$stale $flag" ;;
    esac
  done <<EOF
$(option_values_declared)
EOF

  assert_same "" "$stale"
}

function test_a_valueless_option_is_not_reported_as_taking_one() {
  local wrong=""
  local flag
  for flag in --parallel --strict --simple --detailed --list --rerun-failed; do
    if bashunit::main::option_takes_value "$flag"; then
      wrong="$wrong $flag"
    fi
  done

  assert_same "" "$wrong"
}
