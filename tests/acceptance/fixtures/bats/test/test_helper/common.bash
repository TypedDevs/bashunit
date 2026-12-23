notes() {
  "$BATS_TEST_DIRNAME/../notes.sh" "$@"
}

given_notes() {
  local note
  for note in "$@"; do
    notes add "$note" >/dev/null
  done
}
