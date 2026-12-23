#!/usr/bin/env bats

bats_require_minimum_version 1.5.0

load 'test_helper/bats-support/load'
load 'test_helper/bats-assert/load'
load 'test_helper/common'

setup() {
  export NOTES_FILE="$BATS_TEST_TMPDIR/notes.txt"
}

@test "add: saves the note & repeats it" {
  run notes add "buy milk"

  assert_success
  assert_output "Saved: buy milk"
  [ "$(cat "$NOTES_FILE")" = "buy milk" ]
}

@test "add: needs a text" {
  run -2 notes add

  [[ "$output" == "usage: "* ]]
  [ ! -f "$NOTES_FILE" ]
}

@test "list: prints one note per line" {
  given_notes "buy milk" "call mum" "water the plants"

  run notes list

  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 3 ]
  assert_line --index 0 "buy milk"
  assert_line "call mum"
  refute_line --partial "sugar"
}

@test "list: fails without notes" {
  run notes list

  assert_failure 1
  assert_output --partial "No notes"
}

@test "list: writes the error to stderr" {
  run --separate-stderr notes list

  [ "$output" = "" ]
  [ "$stderr" = "No notes yet" ]
}

@test "prints the help without a command" {
  run notes

  assert_output - <<'EOF'
usage: notes.sh <command>

  add <text>  save a note
  list        print the notes
EOF
}

# bats test_tags=slow
@test "list: prints a thousand notes" {
  [ -n "${RUN_SLOW_TESTS:-}" ] || skip "set RUN_SLOW_TESTS to run it"

  given_notes $(seq 1000)
  run notes list
  [ "${#lines[@]}" -eq 1000 ]
}
