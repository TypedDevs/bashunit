#!/usr/bin/env bash

function test_detect_runtime_error_returns_empty_when_input_is_empty() {
  bashunit::runner::detect_runtime_error ""

  assert_empty "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT"
}

function test_detect_runtime_error_returns_empty_when_no_known_error() {
  bashunit::runner::detect_runtime_error "all good here"

  assert_empty "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT"
}

function test_detect_runtime_error_matches_command_not_found() {
  bashunit::runner::detect_runtime_error "script.sh: line 3: foo: command not found"

  assert_same "line 3: foo: command not found" "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT"
}

function test_detect_runtime_error_matches_syntax_error() {
  bashunit::runner::detect_runtime_error "bash: -c: line 1: syntax error near unexpected token"

  assert_same "-c: line 1: syntax error near unexpected token" "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT"
}

# Bash reports these with a capital letter and "file: line N:" in front, so the
# plain words are the test's own output.
# @data_provider provide_words_that_are_no_diagnostic
function test_detect_runtime_error_ignores_plain_words() {
  bashunit::runner::detect_runtime_error "$1"

  assert_empty "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT"
}

function provide_words_that_are_no_diagnostic() {
  bashunit::data_set "process: killed"
  bashunit::data_set "expected a segmentation fault"
  bashunit::data_set "cannot allocate memory is what the user sees"
  bashunit::data_set "ls: config.json: No such file or directory"
  bashunit::data_set "./deploy.sh: Permission denied"
}

# The message is one line because it is *one line of the capture* -- the
# diagnostic itself, with its source prefix stripped. It used to be the whole
# capture with the newlines deleted, which glued unrelated output onto the end
# ("...command not foundextra"). Anything else the test printed is display
# output, and stays there.
function test_detect_runtime_error_reports_the_diagnostic_line_not_the_whole_capture() {
  local input=$'bash: line 1: foo: command not found\nextra'
  bashunit::runner::detect_runtime_error "$input"

  assert_same "line 1: foo: command not found" "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT"
  assert_same "$input" "$_BASHUNIT_RUNNER_RUNTIME_OUTPUT_OUT"
}

function test_detect_runtime_error_matches_unexpected_eof() {
  bashunit::runner::detect_runtime_error "bash: line 5: unexpected EOF while looking for matching"

  assert_same "line 5: unexpected EOF while looking for matching" "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT"
}

function test_detect_runtime_error_extracts_and_hides_assertion_usage_marker() {
  local input=$'before\nbashunit: assertion usage error: assert_same expects 2 arguments, got 1\nafter'

  bashunit::runner::detect_runtime_error "$input"

  assert_same "assert_same expects 2 arguments, got 1" "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT"
  assert_same $'before\nafter' "$_BASHUNIT_RUNNER_RUNTIME_OUTPUT_OUT"
}

function test_detect_runtime_error_ignores_indented_assertion_usage_marker() {
  local input="  bashunit: assertion usage error: nested output"

  bashunit::runner::detect_runtime_error "$input"

  assert_empty "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT"
  assert_same "$input" "$_BASHUNIT_RUNNER_RUNTIME_OUTPUT_OUT"
}

function test_classify_kill_signal_sigkill_mentions_oom() {
  local output
  output="$(bashunit::runner::classify_kill_signal 137)"

  assert_contains "SIGKILL" "$output"
  assert_contains "memory" "$output"
}

function test_classify_kill_signal_sigterm() {
  assert_contains "SIGTERM" "$(bashunit::runner::classify_kill_signal 143)"
}

function test_classify_kill_signal_timeout() {
  assert_contains "Timed out" "$(bashunit::runner::classify_kill_signal 124)"
}

function test_classify_kill_signal_sigint() {
  assert_contains "SIGINT" "$(bashunit::runner::classify_kill_signal 130)"
}

function test_classify_kill_signal_generic_signal() {
  assert_contains "signal 6" "$(bashunit::runner::classify_kill_signal 134)"
}

function test_classify_kill_signal_empty_for_normal_exit() {
  assert_empty "$(bashunit::runner::classify_kill_signal 1)"
}

# bash translates its diagnostics, so the English phrase list matches nothing
# under a Spanish or Japanese locale and a genuine failure-to-run was reported
# as a plain assertion failure. The exit code carries the same information and
# is locale-independent: 127 is "could not find it", 126 "could not run it".
function test_detect_runtime_error_uses_the_exit_code_when_the_text_is_translated() {
  bashunit::runner::detect_runtime_error \
    "/tmp/x.sh: línea 1: foo: orden no encontrada" 127

  assert_not_empty "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT"
}

function test_detect_runtime_error_uses_the_exit_code_for_not_executable() {
  bashunit::runner::detect_runtime_error \
    "/tmp/x.sh: ligne 1: foo: Permission non accordée" 126

  assert_not_empty "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT"
}

# A failing assertion is not a runtime error, whatever the exit code says about
# the test function itself.
function test_detect_runtime_error_ignores_an_ordinary_failure_exit_code() {
  bashunit::runner::detect_runtime_error "Expected 'a' but got 'b'" 1

  assert_empty "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT"
}

# English text still wins, so the message stays as informative as before.
function test_detect_runtime_error_prefers_the_matched_text_over_the_exit_code() {
  bashunit::runner::detect_runtime_error \
    "/tmp/x.sh: line 1: foo: command not found" 127

  assert_contains "command not found" "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT"
}

# A test can both fail an assertion and hit a runtime error. bashunit prints the
# failure inside the capture subshell, so its own rendering sits in the capture
# ahead of the shell's diagnostic. Extracting from the whole capture then strips
# to the first ": " anywhere -- which lands inside "✗ Failed: <name>" -- and the
# reported error becomes the failure text with the diagnostic glued on the end.
function test_detect_runtime_error_reports_only_the_diagnostic_not_the_captured_failure() {
  local input="✗ Failed: Both
    Expected 'a'
    but got  'b'
    at f_test.sh:2
f_test.sh: line 4: nope: command not found"

  bashunit::runner::detect_runtime_error "$input"

  assert_same "line 4: nope: command not found" "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT"
}

# The formats of Japanese, Chinese and French, where the builtins of Bash write the
# line number in another way than the shell itself.
# @data_provider provide_translated_errors
function test_detect_runtime_error_matches_a_translated_error() {
  local _BASHUNIT_RUNNER_LINE_WORD=$1 _BASHUNIT_RUNNER_LINE_BEFORE=$2 _BASHUNIT_RUNNER_LINE_AFTER=$3
  local _BASHUNIT_RUNNER_TRANSLATED_ERRORS
  _BASHUNIT_RUNNER_TRANSLATED_ERRORS=("$4")

  bashunit::runner::detect_runtime_error "$5"
  assert_not_empty "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT"

  bashunit::runner::detect_runtime_error "$4"
  assert_empty "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT"
}

function provide_translated_errors() {
  local ja="コマンドが見つかりません" zh="没有那个文件或目录" fr="commande introuvable"
  bashunit::data_set " 行 " "" " 行: " "$ja" "x.sh: 行 1: foo: $ja"
  bashunit::data_set " 行 " "" " 行: " "$ja" "x.sh: 1 行: cd: foo: $ja"
  bashunit::data_set " 行 " "第 " " 行：" "$zh" "x.sh: 行 1: foo: $zh"
  bashunit::data_set " 行 " "第 " " 行：" "$zh" "x.sh: 第 1 行： cd: foo: $zh"
  bashunit::data_set " ligne " "ligne " " : " "$fr" "x.sh: ligne 1 : foo : $fr"
}

# This error names no line, so only its words tell that it comes from the shell.
# @data_provider provide_missing_interpreters
function test_detect_runtime_error_matches_a_translated_missing_interpreter() {
  local _BASHUNIT_RUNNER_BAD_INTERPRETER=$1 _BASHUNIT_RUNNER_TRANSLATED_ERRORS
  _BASHUNIT_RUNNER_TRANSLATED_ERRORS=("$2")

  bashunit::runner::detect_runtime_error "x.sh: ./run.sh: /no/such$1: $2"
  assert_same "./run.sh: /no/such$1: $2" "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT"

  bashunit::runner::detect_runtime_error "x.sh: ./run.sh: $2"
  assert_empty "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT"
}

function provide_missing_interpreters() {
  bashunit::data_set ": interpretador incorreto" "Arquivo ou diretório inexistente"
  bashunit::data_set " : mauvais interpréteur" "Aucun fichier ou dossier de ce type"
}

# On old Bash versions, a pattern that starts with the number looked at the rest of
# the output again for every number in it.
function test_detect_runtime_error_is_fast_for_a_large_output() {
  local _BASHUNIT_RUNNER_LINE_WORD=" 行 " _BASHUNIT_RUNNER_LINE_BEFORE="" _BASHUNIT_RUNNER_LINE_AFTER=" 行: "
  local output="count: 5 items ok, line 12 of 99: done"
  local _
  for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
    output="$output"$'\n'"$output"
  done
  local SECONDS=0

  bashunit::runner::detect_runtime_error "$output"

  assert_empty "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT"
  assert_less_than 5 "$SECONDS"
}

function test_detect_runtime_error_ignores_only_the_warning_about_a_language() {
  local missing="No such file or directory"

  bashunit::runner::detect_runtime_error "x.sh: line 1: warning: setlocale: LC_ALL: cannot change locale (xx): $missing"
  assert_empty "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT"

  bashunit::runner::detect_runtime_error "setlocale_test.sh: line 3: /locale/es/LC_MESSAGES/app.mo: $missing"
  assert_not_empty "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT"
}

function test_locate_error_finds_the_place_around_a_long_text() {
  local text="foo: command not found" long
  long="$(printf '%09000d' 0)"

  bashunit::runner::detect_runtime_error "${long}a_test.sh: line 3: $text"
  bashunit::runner::locate_error "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT" "${long}a_test.sh: line 3: $text" "a_test.sh"
  assert_same "$text" "$_BASHUNIT_RUNNER_ERROR_TEXT_OUT"
  assert_same "a_test.sh:3" "$_BASHUNIT_RUNNER_ERROR_LOCATION_OUT"
  assert_same "$long" "$_BASHUNIT_RUNNER_ERROR_OUTPUT_OUT"

  # The long text can start like an error itself.
  bashunit::runner::detect_runtime_error "note: line 5: x ${long}a_test.sh: line 3: $text"
  bashunit::runner::locate_error "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT" \
    "note: line 5: x ${long}a_test.sh: line 3: $text" "a_test.sh"
  assert_same "$text" "$_BASHUNIT_RUNNER_ERROR_TEXT_OUT"
  assert_same "a_test.sh:3" "$_BASHUNIT_RUNNER_ERROR_LOCATION_OUT"

  bashunit::runner::detect_runtime_error "a_test.sh: line 3: $long: command not found"
  bashunit::runner::locate_error "$_BASHUNIT_RUNNER_RUNTIME_ERROR_OUT" \
    "a_test.sh: line 3: $long: command not found" "a_test.sh"
  assert_same "$long: command not found" "$_BASHUNIT_RUNNER_ERROR_TEXT_OUT"
  assert_same "a_test.sh:3" "$_BASHUNIT_RUNNER_ERROR_LOCATION_OUT"
}

# @data_provider provide_errors_with_a_place
function test_locate_error_splits_the_text_from_the_place() {
  local diagnostic=$1 text=$2 location=$3
  bashunit::runner::locate_error "${diagnostic#*: }" $'before\n'"$diagnostic"$'\nafter' "a_test.sh"

  assert_same "$text" "$_BASHUNIT_RUNNER_ERROR_TEXT_OUT"
  assert_same "$location" "$_BASHUNIT_RUNNER_ERROR_LOCATION_OUT"
  assert_same $'before\nafter' "$_BASHUNIT_RUNNER_ERROR_OUTPUT_OUT"
}

function provide_errors_with_a_place() {
  bashunit::data_set "a_test.sh: line 3: foo: command not found" "foo: command not found" "a_test.sh:3"
  bashunit::data_set "release.sh: line 12: x: unbound variable" "x: unbound variable" "release.sh:12"
  bashunit::data_set "a_test.sh: eval: line 7: syntax error near line 9" "eval: syntax error near line 9" "a_test.sh:7"
  # Without a line, and in a file that is not there from here.
  bashunit::data_set "a_test.sh: ./x: /no: bad interpreter: none" "./x: /no: bad interpreter: none" ""
  bashunit::data_set "./gone.sh: line 3: foo: command not found" "./gone.sh: line 3: foo: command not found" ""
  # Only progress of --simple in front, and a line that cannot hold the command.
  bashunit::data_set "F.Fa_test.sh: line 3: foo: command not found" "foo: command not found" "a_test.sh:3"
  bashunit::data_set "release.sh: line 1: foo: command not found" "release.sh: line 1: foo: command not found" ""
}

# An assertion can run into an error of the shell in bashunit itself.
function test_locate_error_does_not_point_into_bashunit() {
  # The runner called this test: a file in src/, or the built file.
  local own="${BASH_SOURCE[1]}: line 40: x: unbound variable"
  bashunit::runner::locate_error "${own#*: }" "$own" "a_test.sh"

  assert_same "$own" "$_BASHUNIT_RUNNER_ERROR_TEXT_OUT"
  assert_empty "$_BASHUNIT_RUNNER_ERROR_LOCATION_OUT"
}

function test_locate_error_keeps_an_error_that_the_output_does_not_hold() {
  bashunit::runner::locate_error "Test timed out after 5s" $'one\ntwo\n\n' "a_test.sh"

  assert_same "Test timed out after 5s" "$_BASHUNIT_RUNNER_ERROR_TEXT_OUT"
  assert_empty "$_BASHUNIT_RUNNER_ERROR_LOCATION_OUT"
  assert_same $'one\ntwo' "$_BASHUNIT_RUNNER_ERROR_OUTPUT_OUT"
}

function test_locate_error_reads_a_line_number_in_another_language() {
  local word=$_BASHUNIT_RUNNER_LINE_WORD
  _BASHUNIT_RUNNER_LINE_WORD=" línea "
  bashunit::runner::locate_error "línea 3: foo: orden no encontrada" \
    "a_test.sh: línea 3: foo: orden no encontrada" "a_test.sh"
  _BASHUNIT_RUNNER_LINE_WORD=$word

  assert_same "foo: orden no encontrada" "$_BASHUNIT_RUNNER_ERROR_TEXT_OUT"
  assert_same "a_test.sh:3" "$_BASHUNIT_RUNNER_ERROR_LOCATION_OUT"
}
