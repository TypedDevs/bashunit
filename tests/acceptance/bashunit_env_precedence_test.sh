#!/usr/bin/env bash
set -euo pipefail

# The order of precedence in docs/configuration.md. `.env` and the `--env` file are read by
# different code: only `.env` keeps a value of the caller when its own one is empty. In
# the `--env` file, an empty boolean is `false` and not the default.
#
# BASHUNIT_SHOW_HEADER is the setting for the files and the environment, and
# BASHUNIT_SIMPLE_OUTPUT the one for the levels with a flag.

function set_up_before_script() {
  BASHUNIT_BIN="$(pwd)/bashunit"
}

function set_up() {
  WORKDIR="$(bashunit::temp_dir)"
  printf '%s\n' '#!/usr/bin/env bash' 'function test_ok() { assert_same 1 1; }' \
    >"$WORKDIR/t_test.sh"
}

# Says "shown" or "hidden" for the run header. The subshell unsets the variable first: CI
# has an `.env`, which exports it to each child, and it wins over `.bashunitrc`.
function _header() { # $1 = ambient BASHUNIT_SHOW_HEADER ("" for unset), $@ = extra args
  local ambient="$1"
  shift
  local output
  if [ -n "$ambient" ]; then
    output=$(cd "$WORKDIR" && BASHUNIT_SHOW_HEADER="$ambient" \
      "$BASHUNIT_BIN" --no-parallel "$@" t_test.sh 2>&1 | strip_ansi) || true
  else
    output=$(cd "$WORKDIR" && unset BASHUNIT_SHOW_HEADER &&
      "$BASHUNIT_BIN" --no-parallel "$@" t_test.sh 2>&1 | strip_ansi) || true
  fi
  # The header is colour-wrapped, so this must run on stripped output: an
  # unstripped match silently never fires and every case reads as "hidden".
  case "$output" in
  *"bashunit - "*) echo "shown" ;;
  *) echo "hidden" ;;
  esac
}

function _simple() { # $@ = args; says "simple" or "verbose"
  local output
  output=$(cd "$WORKDIR" && unset BASHUNIT_SIMPLE_OUTPUT &&
    "$BASHUNIT_BIN" --no-parallel "$@" t_test.sh 2>&1) || true
  case "$output" in
  *"Passed"*) echo "verbose" ;;
  *) echo "simple" ;;
  esac
}

function test_the_builtin_default_shows_the_header() {
  assert_same "shown" "$(_header "")"
}

function test_bashunitrc_beats_the_builtin_default() {
  printf '%s\n' 'BASHUNIT_SHOW_HEADER=false' >"$WORKDIR/.bashunitrc"

  assert_same "hidden" "$(_header "")"
}

function test_the_environment_beats_bashunitrc() {
  printf '%s\n' 'BASHUNIT_SHOW_HEADER=false' >"$WORKDIR/.bashunitrc"

  assert_same "shown" "$(_header "true")"
}

function test_an_env_entry_with_a_value_beats_the_environment() {
  printf '%s\n' 'BASHUNIT_SHOW_HEADER=false' >"$WORKDIR/.env"

  assert_same "hidden" "$(_header "true")"
}

# "Not configured here": .env snapshots and restores values it blanks.
function test_an_empty_env_entry_preserves_the_environment() {
  printf '%s\n' 'BASHUNIT_SHOW_HEADER=' >"$WORKDIR/.env"

  assert_same "shown" "$(_header "true")"
}

function test_the_env_flag_file_beats_dot_env() {
  printf '%s\n' 'BASHUNIT_SHOW_HEADER=true' >"$WORKDIR/.env"
  printf '%s\n' 'BASHUNIT_SHOW_HEADER=false' >"$WORKDIR/custom.env"

  assert_same "hidden" "$(_header "" --env custom.env)"
}

function test_the_env_flag_file_beats_the_environment() {
  printf '%s\n' 'BASHUNIT_SHOW_HEADER=false' >"$WORKDIR/custom.env"

  assert_same "hidden" "$(_header "true" --env custom.env)"
}

# An empty value overrides here and is not the default, which is `true`. So the header is
# hidden.
function test_an_empty_entry_in_the_env_flag_file_is_not_the_default() {
  printf '%s\n' 'BASHUNIT_SHOW_HEADER=' >"$WORKDIR/custom.env"

  assert_same "hidden" "$(_header "true" --env custom.env)"
}

function test_skip_env_file_skips_both_files() {
  printf '%s\n' 'BASHUNIT_SHOW_HEADER=false' >"$WORKDIR/.env"
  printf '%s\n' 'BASHUNIT_SHOW_HEADER=false' >"$WORKDIR/.bashunitrc"

  assert_same "shown" "$(_header "" --skip-env-file)"
}

# The --env file is sourced during flag parsing, so it beats a flag written
# before it and loses to one written after.
function test_a_flag_before_the_env_flag_file_loses_to_it() {
  printf '%s\n' 'BASHUNIT_SIMPLE_OUTPUT=false' >"$WORKDIR/custom.env"

  assert_same "verbose" "$(_simple --simple --env custom.env)"
}

function test_a_flag_after_the_env_flag_file_wins() {
  printf '%s\n' 'BASHUNIT_SIMPLE_OUTPUT=false' >"$WORKDIR/custom.env"

  assert_same "simple" "$(_simple --env custom.env --simple)"
}
