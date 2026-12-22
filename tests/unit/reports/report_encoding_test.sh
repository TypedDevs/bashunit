#!/usr/bin/env bash
set -euo pipefail

# A report is UTF-8. One other byte in the output of a test makes a JUnit or JSON file
# unreadable, and with it the results of all tests.

# @data_provider provide_texts
function test_bytes_that_are_not_utf_8_are_replaced() {
  bashunit::reports::valid_text_to_slot "$2"

  assert_same "$1" "$_BASHUNIT_REPORTS_VALID_TEXT_OUT"
}

function provide_texts() {
  bashunit::data_set "" ""
  bashunit::data_set $'plain ~!"\\ text\twith\nlines\n' $'plain ~!"\\ text\twith\nlines\n'
  bashunit::data_set "café 日本 🎉 ñ" "café 日本 🎉 ñ"
  bashunit::data_set $'\033[31m✗\033[0m red' $'\033[31m✗\033[0m red'
  # An accent in Latin-1, alone and in front of another letter.
  bashunit::data_set "caf�" $'caf\351'
  bashunit::data_set "caf� één"$'\n'"two"$'\n' $'caf\351 \303\251\303\251n\ntwo\n'
  # The start of a letter, its end, and one that has a shorter form.
  bashunit::data_set "a�b" $'a\303b'
  bashunit::data_set "a��b" $'a\346\227b'
  bashunit::data_set "�a" $'\251a'
  bashunit::data_set "��" $'\300\257'
  # Valid as a sequence, but not a character: half of a pair, and U+FFFF, which XML refuses.
  bashunit::data_set "���x" $'\355\240\200x'
  bashunit::data_set "���x" $'\357\277\277x'
  bashunit::data_set "��" $'\377\376'
}

# Long enough that the line is not looked at in one piece.
function test_a_long_line_keeps_its_letters() {
  local text broken=$'\351' i
  text="xé日🎉"
  for ((i = 0; i < 9; i++)); do text="$text$text" broken="$broken$broken"; done

  bashunit::reports::valid_text_to_slot "$text$broken$text"

  # Each letter 1024 times, and "�" for each of the 512 bytes.
  assert_same "1024 1024 1024 1024 512 0" "$(printf '%s\n' "$_BASHUNIT_REPORTS_VALID_TEXT_OUT" | env LC_ALL=C awk '{
    print gsub(/x/, ""), gsub(/é/, ""), gsub(/日/, ""), gsub(/🎉/, ""), gsub(/�/, ""), length($0)
  }')"
}

# @data_provider provide_modes
function test_reports_of_a_test_with_other_bytes_are_complete() {
  local dir
  dir="$(bashunit::temp_dir)"
  printf '%s\n' 'function test_latin() {' '  echo "from the test"; printf "caf\351\n"' \
    "  assert_same \$'caf\\351' cafe" '}' >"$dir/a_test.sh"

  (cd "$dir" && "$BASHUNIT_ROOT/bashunit" --skip-env-file --no-color "$1" --log-junit r.xml --report-json r.json \
    --report-md r.md --report-tap r.tap --report-html r.html a_test.sh >out.txt 2>&1) || true

  assert_contains 'message="Expected &apos;caf�&apos; but got &apos;cafe&apos;"' "$(cat "$dir/r.xml")"
  assert_contains $'from the test\ncaf�' "$(cat "$dir/r.xml")"
  assert_contains "Expected 'caf�'" "$(cat "$dir/r.json")"
  assert_contains "    Expected 'caf�'" "$(cat "$dir/r.tap")"
  assert_contains "caf�" "$(cat "$dir/r.md")"
  assert_contains "caf�" "$(cat "$dir/r.html")"
  assert_not_contains "sed: " "$(cat "$dir/out.txt")"
}

function provide_modes() {
  bashunit::data_set --no-parallel
  bashunit::data_set --parallel
}

function set_up_before_script() {
  BASHUNIT_ROOT="$PWD"
}
