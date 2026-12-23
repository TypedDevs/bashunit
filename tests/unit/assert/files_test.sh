#!/usr/bin/env bash


function set_up() {
  export BASHUNIT_SIMPLE_OUTPUT=false
}

function test_successful_assert_file_exists() {
  local a_file="$(bashunit::current_dir)/$(bashunit::current_filename)"

  assert_empty "$(assert_file_exists "$a_file")"
}

function test_unsuccessful_assert_file_exists() {
  local a_file="a_random_file_that_will_not_exist"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert file exists" "$a_file" "to exist, but it does not")" \
    "$(assert_file_exists "$a_file")"
}

function test_assert_file_exists_should_not_work_with_folders() {
  local a_dir="$(bashunit::current_dir)"

  assert_same "$(bashunit::console_results::print_failed_test \
    "Assert file exists should not work with folders" "$a_dir" "to be a file, but it is not")" \
    "$(assert_file_exists "$a_dir")"
}

function test_successful_assert_file_not_exists() {
  local a_file="a_random_file_that_will_not_exist"

  assert_empty "$(assert_file_not_exists "$a_file")"
}

function test_unsuccessful_assert_file_not_exists() {
  local a_file="$(bashunit::current_dir)/$(bashunit::current_filename)"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert file not exists" "$a_file" "to not exist, but it does")" \
    "$(assert_file_not_exists "$a_file")"
}

function test_successful_assert_is_file() {
  local a_file="$(bashunit::current_dir)/$(bashunit::current_filename)"

  assert_empty "$(assert_is_file "$a_file")"
}

function test_unsuccessful_assert_is_file() {
  local a_file="a_random_file_that_will_not_exist"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert is file" "$a_file" "to be a file, but it does not exist")" \
    "$(assert_is_file "$a_file")"
}

function test_unsuccessful_assert_is_file_when_a_folder_is_given() {
  local a_folder="$(bashunit::current_dir)"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert is file when a folder is given" "$a_folder" "to be a file, but it is not")" \
    "$(assert_is_file "$a_folder")"
}

function test_successful_assert_is_file_empty() {
  local path
  path="$(bashunit::temp_file empty)"

  assert_empty "$(assert_is_file_empty "$path")"
}

function test_unsuccessful_assert_is_file_empty() {
  local a_file="$(bashunit::current_dir)/$(bashunit::current_filename)"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert is file empty" "$a_file" "to be empty, but it is not")" \
    "$(assert_is_file_empty "$a_file")"
}

# A typo in the path would make them pass otherwise.
# @data_provider provide_assertions_about_a_file
function test_a_path_without_a_file_fails() {
  local dir
  dir="$(bashunit::temp_dir)"
  ln -s nowhere "$dir/link"

  assert_assertion_fails_with "$2, but it does not exist" "$1" "$dir/missing" "text"
  assert_assertion_fails_with "$2, but it does not exist" "$1" "$dir/link" "text"
  assert_assertion_fails_with "$2, but it is a directory" "$1" "$dir" "text"
}

function provide_assertions_about_a_file() {
  bashunit::data_set assert_is_file_empty "to be empty"
  bashunit::data_set assert_file_contains "to be a file"
  bashunit::data_set assert_file_not_contains "to be a file"
}

function test_a_folder_is_no_file_to_compare() {
  local dir
  dir="$(bashunit::temp_dir)"
  echo text >"$dir/a"

  assert_assertion_fails_with "$dir'    to be a file, but it is not" assert_files_equals "$dir/a" "$dir"
  assert_assertion_fails_with "$dir'    to be a file, but it is not" assert_files_not_equals "$dir" "$dir/a"
}

function test_the_output_of_a_command_is_a_file_for_the_content_assertions() {
  assert_file_contains <(echo "some text") "text"
  assert_file_not_contains <(echo "some text") "other"
  assert_file_contains - "text" <<<"some text"
  assert_file_not_contains /dev/stdin "other" <<<"some text"
}

# grep takes each line of a text as one of its own, so one of them was enough.
function test_a_text_with_several_lines_is_in_the_file_as_a_whole() {
  local file
  file="$(bashunit::temp_file)"
  printf 'one\ntwo\nthree\n' >"$file"

  assert_file_contains "$file" $'one\ntwo'
  assert_file_contains "$file" $'three\n'
  assert_file_contains - $'two\nthree' <"$file"
  assert_file_not_contains "$file" $'two\none'
  assert_file_not_contains "$file" $'three\n\n'
  assert_assertion_fails_with "to contain" assert_file_contains "$file" $'one\nmissing'
  assert_assertion_fails_with "to contain" assert_file_contains "$file" $'missing\n'
  assert_assertion_fails_with "to not contain" assert_file_not_contains "$file" $'one\ntwo'
}

# In a language with UTF-8, the grep of macOS finds nothing in a line with another byte.
function test_a_line_with_other_bytes_is_searched() {
  local LC_ALL=${LC_ALL:-} file
  if bashunit::check_os::is_macos; then LC_ALL=en_US.UTF-8; fi
  file="$(bashunit::temp_file)"
  printf 'one\ncaf\351 ERROR\ntwo \303\261\n' >"$file"

  assert_file_contains "$file" "ERROR"
  assert_file_contains "$file" $'\351 ERROR'
  assert_file_contains "$file" "ñ"
  assert_file_contains "$file" $'ERROR\ntwo'
  assert_assertion_fails_with "to not contain" assert_file_not_contains "$file" "ERROR"
}

function test_the_content_assertions_fail_for_a_file_that_cannot_be_read() {
  local file
  file="$(bashunit::temp_file)"
  chmod 000 "$file"
  if [ -r "$file" ]; then
    bashunit::skip "this user can read every file" && return
  fi

  assert_assertion_fails_with "to be readable, but it is not" assert_file_contains "$file" "text"
  assert_assertion_fails_with "to be readable, but it is not" assert_file_contains "$file" $'two\nlines'
  assert_assertion_fails_with "to be readable, but it is not" assert_file_not_contains "$file" "text"
}

function test_successful_assert_files_equals() {
  local expected actual
  expected="$(bashunit::temp_file expected)"
  actual="$(bashunit::temp_file actual)"

  local file_content="My multiline file
  Special char: \$, \*, and \\

  another extra line"

  echo "$file_content" >"$expected"
  echo "$file_content" >"$actual"

  assert_empty "$(assert_files_equals "$expected" "$actual")"
}

function test_fails_assert_files_equals() {
  local expected actual
  expected="$(bashunit::temp_file expected)"
  actual="$(bashunit::temp_file actual)"

  echo -e "same\noriginal content" >"$expected"
  echo -e "same\ndifferent content" >"$actual"

  assert_contains "Fails assert files equals" \
    "$(assert_files_equals "$expected" "$actual")"
}

function provide_missing_comparison_files() {
  local assertion
  for assertion in assert_files_equals assert_files_not_equals; do
    bashunit::data_set "$assertion" expected
    bashunit::data_set "$assertion" actual
    bashunit::data_set "$assertion" both
  done
}

# @data_provider provide_missing_comparison_files
function test_file_comparison_fails_when_a_file_is_missing() {
  local assertion="$1" missing="$2"
  local directory expected actual missing_path output
  directory="$(bashunit::temp_dir)"
  expected="$directory/expected"
  actual="$directory/actual"
  missing_path="$expected"
  if [ "$missing" = actual ]; then
    printf 'content\n' >"$expected"
    missing_path="$actual"
  elif [ "$missing" = expected ]; then
    printf 'content\n' >"$actual"
  fi

  output="$("$assertion" "$expected" "$actual" 2>&1)"

  assert_contains "$missing_path" "$output"
  assert_contains "to exist, but it does not" "$output"
  assert_not_contains "to have other content than" "$output"
  assert_not_contains "diff:" "$output"
}

function test_successful_assert_files_not_equals() {
  local expected actual
  expected="$(bashunit::temp_file expected)"
  actual="$(bashunit::temp_file actual)"

  echo -e "same\noriginal content" >"$expected"
  echo -e "same\ndifferent content" >"$actual"

  assert_empty "$(assert_files_not_equals "$expected" "$actual")"
}

function test_fails_assert_files_not_equals() {
  local expected actual
  expected="$(bashunit::temp_file expected)"
  actual="$(bashunit::temp_file actual)"

  echo "same content" >"$expected"
  echo "same content" >"$actual"

  assert_contains "to have other content than" \
    "$(assert_files_not_equals "$expected" "$actual")"
}

function test_successful_assert_file_contains() {
  local file
  file="$(bashunit::temp_file contents)"
  echo -e "original content" >"$file"

  assert_successful_code "$(assert_file_contains "$file" "original content")"
}

function test_fails_assert_file_contains() {
  local file
  file="$(bashunit::temp_file contents)"
  echo -e "original content" >"$file"

  assert_contains \
    "$(bashunit::console_results::print_failed_test "Fails assert file contains" \
    "${file}" "to contain" "non-existing-str")" \
    "$(assert_file_contains "$file" "non-existing-str")"
}

# A pattern that starts with a dash is a pattern, not an option. grep read it
# as one and failed the assertion with "grep: invalid option" (#1108).
function test_assert_file_contains_accepts_a_pattern_starting_with_a_dash() {
  local file
  file="$(bashunit::temp_file dash_pattern)"
  printf 'ssh -o BatchMode=yes host uptime\n' >"$file"

  # A passing assertion prints nothing; the bug printed grep's usage text.
  assert_empty "$(assert_file_contains "$file" "-o BatchMode=yes" 2>&1)"
}

function test_assert_file_not_contains_accepts_a_pattern_starting_with_a_dash() {
  local file
  file="$(bashunit::temp_file dash_pattern_absent)"
  printf 'ssh host uptime\n' >"$file"

  assert_empty "$(assert_file_not_contains "$file" "-o BatchMode=yes" 2>&1)"
}

# The needle is a literal string in both directions: assert_file_contains says
# so with `grep -F`, and its negative counterpart has to agree or `a.c` matches
# `abc` only when you assert the absence (#1108).
function test_assert_file_not_contains_treats_the_needle_as_a_literal() {
  local file
  file="$(bashunit::temp_file literal_needle)"
  printf 'abc\n' >"$file"

  assert_empty "$(assert_file_not_contains "$file" "a.c" 2>&1)"
}

function test_successful_assert_file_not_contains() {
  local file
  file="$(bashunit::temp_file contents)"
  echo -e "original content" >"$file"

  assert_successful_code "$(assert_file_not_contains "$file" "non-existing-str")"
}

function test_fails_assert_file_not_contains() {
  local file
  file="$(bashunit::temp_file contents)"
  echo -e "original content" >"$file"

  assert_contains \
    "$(bashunit::console_results::print_failed_test "Fails assert file not contains" \
    "${file}" "to not contain" "original content")" \
    "$(assert_file_not_contains "$file" "original content")"
}

function test_successful_assert_file_permissions() {
  bashunit::skip_on windows "Git Bash fakes POSIX permissions"

  local file
  file="$(bashunit::temp_file permissions)"
  touch "$file"
  chmod 600 "$file"

  assert_empty "$(assert_file_permissions "600" "$file")"

  rm "$file"
}

function test_successful_assert_file_permissions_accepts_leading_zero() {
  bashunit::skip_on windows "Git Bash fakes POSIX permissions"

  local file
  file="$(bashunit::temp_file permissions)"
  touch "$file"
  chmod 755 "$file"

  assert_empty "$(assert_file_permissions "0755" "$file")"

  rm "$file"
}

function test_unsuccessful_assert_file_permissions() {
  bashunit::skip_on windows "Git Bash fakes POSIX permissions"

  local file
  file="$(bashunit::temp_file permissions)"
  touch "$file"
  chmod 600 "$file"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert file permissions" "$file" "to have permissions 644, but it has 600")" \
    "$(assert_file_permissions "644" "$file")"

  rm "$file"
}

function test_unsuccessful_assert_file_permissions_when_file_does_not_exist() {
  local file="a_random_file_that_will_not_exist"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
    "Unsuccessful assert file permissions when file does not exist" \
    "$file" "to have permissions 644, but it does not exist")" \
    "$(assert_file_permissions "644" "$file")"
}

# Symlinks are invisible to every other filesystem assertion: -f and -e follow
# the link, so a link and its target look identical, and a dangling link reads
# as "does not exist" -- the same as a path that was never created.
function symlink_fixture_dir() {
  bashunit::temp_dir
}

function test_successful_assert_is_symlink() {
  bashunit::skip_on windows "Git Bash does not create real symlinks"
  local dir
  dir=$(symlink_fixture_dir)
  : >"$dir/target"
  ln -s "$dir/target" "$dir/link"

  assert_empty "$(assert_is_symlink "$dir/link")"
}

# The case nothing covers today: a link whose target is gone is still a link.
function test_successful_assert_is_symlink_when_the_target_is_missing() {
  bashunit::skip_on windows "Git Bash does not create real symlinks"
  local dir
  dir=$(symlink_fixture_dir)
  ln -s "$dir/never_created" "$dir/dangling"

  assert_empty "$(assert_is_symlink "$dir/dangling")"
}

function test_unsuccessful_assert_is_symlink_on_a_regular_file() {
  bashunit::skip_on windows "Git Bash does not create real symlinks"
  local dir
  dir=$(symlink_fixture_dir)
  : >"$dir/plain"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Unsuccessful assert is symlink on a regular file" \
      "$dir/plain" "to be a symlink, but it is not")" \
    "$(assert_is_symlink "$dir/plain")"
}

function test_successful_assert_is_not_symlink() {
  bashunit::skip_on windows "Git Bash does not create real symlinks"
  local dir
  dir=$(symlink_fixture_dir)
  : >"$dir/plain"

  assert_empty "$(assert_is_not_symlink "$dir/plain")"
}

function test_unsuccessful_assert_is_not_symlink() {
  bashunit::skip_on windows "Git Bash does not create real symlinks"
  local dir
  dir=$(symlink_fixture_dir)
  : >"$dir/target"
  ln -s "$dir/target" "$dir/link"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Unsuccessful assert is not symlink" \
      "$dir/link" "to not be a symlink, but it is")" \
    "$(assert_is_not_symlink "$dir/link")"
}

function test_successful_assert_symlink_to() {
  bashunit::skip_on windows "Git Bash does not create real symlinks"
  local dir
  dir=$(symlink_fixture_dir)
  : >"$dir/target"
  ln -s "$dir/target" "$dir/link"

  assert_empty "$(assert_symlink_to "$dir/target" "$dir/link")"
}

function test_unsuccessful_assert_symlink_to_reports_both_targets() {
  bashunit::skip_on windows "Git Bash does not create real symlinks"
  local dir
  dir=$(symlink_fixture_dir)
  : >"$dir/target"
  ln -s "$dir/target" "$dir/link"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Unsuccessful assert symlink to reports both targets" \
      "$dir/other" "to be the target of ${dir}/link, but got" "$dir/target")" \
    "$(assert_symlink_to "$dir/other" "$dir/link")"
}

function test_unsuccessful_assert_symlink_to_on_a_regular_file() {
  bashunit::skip_on windows "Git Bash does not create real symlinks"
  local dir
  dir=$(symlink_fixture_dir)
  : >"$dir/plain"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Unsuccessful assert symlink to on a regular file" \
      "$dir/plain" "to be a symlink, but it is not")" \
    "$(assert_symlink_to "$dir/whatever" "$dir/plain")"
}

# Files had no readable/writable/executable checks and no not-empty, so a test
# of a generated script fell back to `assert_true test -x`, losing the message
# that is the reason these assertions exist (#1024).

function file_perm_fixture() { # $1 = basename, $2 = mode, $3 = content
  local file="$(bashunit::temp_dir)/$1"
  printf '%s' "${3:-}" >"$file"
  chmod "$2" "$file"
  printf '%s' "$file"
}

function test_successful_assert_is_file_readable() {
  local file
  file="$(file_perm_fixture readable 644 "x")"

  assert_empty "$(assert_is_file_readable "$file")"
}

function test_unsuccessful_assert_is_file_readable() {
  bashunit::skip_on windows "Git Bash fakes POSIX permissions"
  bashunit::skip_if "[ \"$(id -u)\" -eq 0 ]" "root reads a file whatever its mode"
  local file
  file="$(file_perm_fixture unreadable 000 "x")"

  assert_same \
    "$(bashunit::console_results::print_failed_test "Unsuccessful assert is file readable" \
      "$file" "to be readable, but it is not")" \
    "$(assert_is_file_readable "$file")"
}

function test_assert_is_file_readable_says_a_missing_path_does_not_exist() {
  local file="$(bashunit::temp_dir)/nope"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Assert is file readable says a missing path does not exist" \
      "$file" "to be readable, but it does not exist")" \
    "$(assert_is_file_readable "$file")"
}

function test_assert_is_file_readable_rejects_a_directory() {
  local dir
  dir="$(bashunit::temp_dir)"

  assert_same \
    "$(bashunit::console_results::print_failed_test \
      "Assert is file readable rejects a directory" \
      "$dir" "to be readable, but it is not a file")" \
    "$(assert_is_file_readable "$dir")"
}

function test_successful_assert_is_file_not_readable() {
  bashunit::skip_on windows "Git Bash fakes POSIX permissions"
  bashunit::skip_if "[ \"$(id -u)\" -eq 0 ]" "root reads a file whatever its mode"
  local file
  file="$(file_perm_fixture unreadable_ok 000 "x")"

  assert_empty "$(assert_is_file_not_readable "$file")"
}

function test_unsuccessful_assert_is_file_not_readable() {
  local file
  file="$(file_perm_fixture readable_fail 644 "x")"

  assert_same \
    "$(bashunit::console_results::print_failed_test "Unsuccessful assert is file not readable" \
      "$file" "to not be readable, but it is")" \
    "$(assert_is_file_not_readable "$file")"
}

function test_successful_assert_is_file_writable() {
  local file
  file="$(file_perm_fixture writable 644 "x")"

  assert_empty "$(assert_is_file_writable "$file")"
}

function test_unsuccessful_assert_is_file_writable() {
  bashunit::skip_on windows "Git Bash fakes POSIX permissions"
  bashunit::skip_if "[ \"$(id -u)\" -eq 0 ]" "root writes a file whatever its mode"
  local file
  file="$(file_perm_fixture unwritable 444 "x")"

  assert_same \
    "$(bashunit::console_results::print_failed_test "Unsuccessful assert is file writable" \
      "$file" "to be writable, but it is not")" \
    "$(assert_is_file_writable "$file")"
}

function test_successful_assert_is_file_not_writable() {
  bashunit::skip_on windows "Git Bash fakes POSIX permissions"
  bashunit::skip_if "[ \"$(id -u)\" -eq 0 ]" "root writes a file whatever its mode"
  local file
  file="$(file_perm_fixture unwritable_ok 444 "x")"

  assert_empty "$(assert_is_file_not_writable "$file")"
}

function test_successful_assert_is_file_executable() {
  bashunit::skip_on windows "Git Bash fakes POSIX permissions"
  local file
  file="$(file_perm_fixture executable 755 "#!/usr/bin/env bash")"

  assert_empty "$(assert_is_file_executable "$file")"
}

function test_unsuccessful_assert_is_file_executable() {
  bashunit::skip_on windows "Git Bash fakes POSIX permissions"
  local file
  file="$(file_perm_fixture not_executable 644 "x")"

  assert_same \
    "$(bashunit::console_results::print_failed_test "Unsuccessful assert is file executable" \
      "$file" "to be executable, but it is not")" \
    "$(assert_is_file_executable "$file")"
}

function test_successful_assert_is_file_not_executable() {
  bashunit::skip_on windows "Git Bash fakes POSIX permissions"
  local file
  file="$(file_perm_fixture not_executable_ok 644 "x")"

  assert_empty "$(assert_is_file_not_executable "$file")"
}

function test_unsuccessful_assert_is_file_not_executable() {
  bashunit::skip_on windows "Git Bash fakes POSIX permissions"
  local file
  file="$(file_perm_fixture executable_fail 755 "x")"

  assert_same \
    "$(bashunit::console_results::print_failed_test "Unsuccessful assert is file not executable" \
      "$file" "to not be executable, but it is")" \
    "$(assert_is_file_not_executable "$file")"
}

function test_successful_assert_is_file_not_empty() {
  local file
  file="$(file_perm_fixture not_empty 644 "content")"

  assert_empty "$(assert_is_file_not_empty "$file")"
}

# A file holding a single newline is not empty: `[ -s ]` agrees, and a test
# asserting "the report was written" should not care that it is one line.
function test_assert_is_file_not_empty_accepts_a_single_newline() {
  local file
  file="$(file_perm_fixture newline_only 644 "
")"

  assert_empty "$(assert_is_file_not_empty "$file")"
}

function test_unsuccessful_assert_is_file_not_empty() {
  local file
  file="$(file_perm_fixture zero_bytes 644 "")"

  assert_same \
    "$(bashunit::console_results::print_failed_test "Unsuccessful assert is file not empty" \
      "$file" "to not be empty, but it is")" \
    "$(assert_is_file_not_empty "$file")"
}

# Consistent with every filesystem assertion but the assert_is_symlink family
# (#981): the check follows through to the target.
function test_the_new_file_assertions_follow_a_symlink_to_its_target() {
  bashunit::skip_on windows "Git Bash does not create real symlinks"
  local dir target link
  dir="$(bashunit::temp_dir)"
  target="$dir/symlink_target"
  link="$dir/symlink_to_target"
  printf 'content' >"$target"
  chmod 755 "$target"
  ln -s "$target" "$link"

  assert_empty "$(assert_is_file_readable "$link")"
  assert_empty "$(assert_is_file_executable "$link")"
  assert_empty "$(assert_is_file_not_empty "$link")"
}

function test_the_new_file_assertions_report_a_missing_argument_as_a_usage_error() {
  local output
  local ec=0
  # `|| ec=$?`: the assertion returns 2, and under --strict a bare assignment
  # from a failing command substitution ends the test.
  output="$(assert_is_file_executable 2>&1)" || ec=$?

  assert_equals "2" "$ec"
  assert_contains "usage error" "$output"
  assert_contains "assert_is_file_executable" "$output"
}
