---
description: "Move a bats-core test suite to bashunit: a script that rewrites your tests, what each bats command becomes, what behaves differently, and a comparison of both."
---

# Migrating from bats

The script `bats-to-bashunit.sh` rewrites the test files of [bats](https://github.com/bats-core/bats-core) as bashunit test files. It converts tests, hooks, `run`, conditions such as `[ "$status" -eq 0 ]`, and the assertions of bats-assert and bats-file. Above a line that it cannot convert, it writes a comment with `TODO(bats)`.

This page shows how to use the script, what each command becomes and what behaves differently. If you are still deciding, read the [comparison](#comparison) first.

## Convert your suite

### 1. Install bashunit

See [Installation](/installation). The converted files need version 0.54.0 or newer.

### 2. Download the script

```bash
curl -fsSLO https://raw.githubusercontent.com/TypedDevs/bashunit/main/tools/bats-to-bashunit.sh
```

### 3. Run it on your tests

Give it the folder with your `.bats` files:

```bash
bash bats-to-bashunit.sh test
```

It writes a new file next to each test file, and next to each helper file that needs changes. It reads subfolders too. Other projects in them, such as bats itself, are left out and named. Your files stay as they are, and the script does not overwrite any.

```
test/test_helper/common.bash -> test/test_helper/common.sh
test/notes.bats -> test/notes_test.sh
test/notes_test.sh:49: use assert_exec with --stdout and --stderr
```

The last line names a place that needs your work.

When a test file loads a helper file through a variable, as in `load "$HELPERS/common"`, the script looks for it in the folders around the test file. If it says that it did not find the file, name it too:

```bash
bash bats-to-bashunit.sh test helpers/common.bash
```

### 4. Finish the marked lines

Search for `TODO(bats)` in the new files. The comment says what is missing:

::: code-group
```bash [Marked]
function test_list_writes_the_error_to_stderr() {
  # TODO(bats): use assert_exec with --stdout and --stderr
  run --separate-stderr notes list

  assert_same "" "$output"
  assert_same "No notes yet" "$stderr"
}
```
```bash [Finished]
function test_list_writes_the_error_to_stderr() {
  assert_exec "notes list" --exit 1 --stdout "" --stderr "No notes yet"
}
```
:::

| Comment | What to do |
|---|---|
| `use assert_exec with --stdout and --stderr` | Check both streams with [`assert_exec`](/assertions#assert-exec), as above. |
| `bashunit has no run` | The script cannot convert this `run`, for example inside of `$(...)`, with `--keep-empty-lines` or in front of an assertion. Write `output=$(command 2>&1) && status=0 \|\| status=$?`. To check that an assertion fails, use [`assert_assertion_fails`](/assertions#assert-assertion-fails). |
| `a failed assertion always fails the test, use a condition` | In bats, the test goes on after `assert_output "x" \|\| true`. Write `[ "$output" = "x" ]` instead of the assertion. |
| `bashunit runs this once per file, bats before each test; does it belong in set_up?` | Move the line into `set_up` when each test needs it again, for example an `mkdir` in the temporary folder. Otherwise delete the comment. |
| `assert_matches looks at each line, so ^ and $ mean its start and its end` | Delete the comment when that is fine. To check the start of the whole text, write `[[ "$output" =~ ^v ]]`. |
| `the suite has its own assert_…` | One of your functions has the name of a bashunit assertion. Rename yours, or finish the line by hand. |
| `the script did not find this file, name it as well` | Delete the new test file, and run the script again with the path of this helper file too, as in step 3. |
| `bashunit has no version of this library` | The line loaded a library other than bats-support, bats-assert and bats-file. For mocks and spies, see [Test doubles](/test-doubles). |
| `bashunit has no setup_suite, use a bootstrap file` | Move the commands into a [bootstrap file](/configuration#bootstrap). |
| `bashunit has no file descriptor 3` | Print to `>&2` instead of `>&3`. |
| `bashunit has no …` | Write the check yourself, for example with `assert_true` and a command. |
| `bashunit does not set BATS_…` | Set the variable yourself, or remove its use. Until then, the test ends there when the variable is a folder. |
| `bashunit runs this function as a test, give it another name` | Rename the helper function, because its name starts with `test_`. |
| `bashunit adds these tags to every test of the file` | bats lets you change `file_tags` in the middle of a file. Use `# @tag` above the tests instead. |
| `bats-file reads this text as a regular expression, bashunit as plain text` | Use `assert_matches` with the content of the file when the text is a pattern. |
| `compare with "$output", for example with assert_same` | The options of this assertion have no counterpart. Compare `$output` yourself. |
| `a bashunit assertion does not read the standard input` | Pass the text as an argument. |
| `a pipe hides the result of run, write it into output=$(...)` and `write the pipe into output=$(...)` | Put the whole pipe into the brackets: `output=$(notes list \| sort)`. |
| `convert this file by hand, its name does not end in .bash` | The script converts helper files only when they are named `….bash`, because the new file is named `….sh`. |
| `the script cannot read the command that starts here` | The line below is as it was. Please [report it](https://github.com/TypedDevs/bashunit/issues). |

### 5. Run the new tests

```bash
./lib/bashunit test
```

Compare the number of tests with the output of `bats --count --recursive test`. When a test fails that passed before, look for the reason in [What behaves differently](#what-behaves-differently).

### 6. Remove bats

Delete the `.bats` files and the bats libraries, which are often Git submodules below `test/test_helper/`. Delete a `.bash` helper file only when it has a new `.sh` version. Then change the command in your CI, see [Command line](#command-line).

## A test, side by side

::: code-group
```bash [bats]
setup() {
  load 'test_helper/bats-support/load'
  load 'test_helper/bats-assert/load'
  export NOTES_FILE="$BATS_TEST_TMPDIR/notes.txt"
}

@test "add: saves the note" {
  run ./notes.sh add "buy milk"

  assert_success
  assert_output "Saved: buy milk"
  [ "$(cat "$NOTES_FILE")" = "buy milk" ]
}
```
```bash [Converted]
# bashunit: errexit

function set_up() {
  TEST_TMPDIR="$(bashunit::temp_dir)"
  export NOTES_FILE="$TEST_TMPDIR/notes.txt"
}

function test_add_saves_the_note() {
  output=$(./notes.sh add "buy milk" 2>&1) && status=0 || status=$?

  assert_same 0 "$status"
  assert_same "Saved: buy milk" "$output"
  assert_same "buy milk" "$(cat "$NOTES_FILE")"
}
```
```bash [Written by hand]
function set_up() {
  export NOTES_FILE="$(bashunit::temp_file)"
}

function test_add_saves_the_note() {
  assert_exec "./notes.sh add 'buy milk'" --exit 0 --stdout "Saved: buy milk"
  assert_same "buy milk" "$(cat "$NOTES_FILE")"
}
```
:::

The converted test keeps the variables `$status`, `$output` and `$lines`, so the code around them still works. A new test does not need them.

## What each command becomes

### Tests and hooks

| bats | bashunit |
|---|---|
| `@test "adds two numbers" {` | `function test_adds_two_numbers() {` |
| `setup() {` | `function set_up() {` |
| `teardown() {` | `function tear_down() {` |
| `setup_file() {` | `function set_up_before_script() {` |
| `teardown_file() {` | `function tear_down_after_script() {` |
| `load 'helper'` | `source "$TEST_DIRNAME/helper.bash"` |
| `# bats test_tags=slow` | `# @tag slow` |
| `# bats file_tags=slow` | `# @tags slow` |

### Commands and conditions

| bats | bashunit |
|---|---|
| `run notes list` | `output=$(notes list 2>&1) && status=0 \|\| status=$?` |
| `[ "$status" -eq 0 ]` | `assert_same 0 "$status"` |
| `[ "$status" -ne 0 ]` | `assert_not_same 0 "$status"` |
| `[ "$output" = "Saved" ]` | `assert_same "Saved" "$output"` |
| `[ -z "$output" ]` | `assert_empty "$output"` |
| `[ "$count" -gt 2 ]` | `assert_greater_than 2 "$count"` |
| `[ -f "$file" ]` | `assert_file_exists "$file"` |
| `[ "$a" -nt "$b" ]` | `assert_true [ "$a" -nt "$b" ]` |
| `[[ "$output" == *"Saved"* ]]` | `assert_contains "Saved" "$output"` |
| `[[ "$output" == "Saved"* ]]` | `assert_string_starts_with "Saved" "$output"` |
| `[[ "$output" =~ v[0-9]+ ]]` | `assert_matches 'v[0-9]+' "$output"` |
| `skip "needs docker"` | `bashunit::skip_if true "needs docker"` |
| `fail "wrong"` | `bashunit::fail "wrong"` |

`run -2 notes add` and `run ! notes add` also get an assertion about `$status`. When a test uses `$lines`, the script adds a line that fills it.

A condition without a matching assertion stays as it is, for example `[[ "$output" == v?.* ]]` or `[[ "$output" =~ ^v ]]`. Conditions in `if`, `while`, `&&` and `||` stay too.

### bats-assert

| bats | bashunit |
|---|---|
| `assert_success` | `assert_same 0 "$status"` |
| `assert_failure` | `assert_not_same 0 "$status"` |
| `assert_failure 2` | `assert_same 2 "$status"` |
| `assert_output "Saved"` | `assert_same "Saved" "$output"` |
| `assert_output --partial "Saved"` | `assert_contains "Saved" "$output"` |
| `assert_output --regexp 'v[0-9]+'` | `assert_matches 'v[0-9]+' "$output"` |
| `refute_output` | `assert_empty "$output"` |
| `refute_output --partial "error"` | `assert_not_contains "error" "$output"` |
| `assert_line --index 0 "Saved"` | `assert_same "Saved" "${lines[0]}"` |
| `assert_line --partial "Saved"` | `assert_contains "Saved" "$output"` |
| `assert_line "Saved"` | `assert_contains $'\n'"Saved"$'\n' $'\n'"$output"$'\n'` |
| `assert_equal "$actual" "expected"` | `assert_same "expected" "$actual"` |
| `assert_regex "$version" 'v[0-9]+'` | `assert_matches 'v[0-9]+' "$version"` |
| `assert grep -q "x" "$file"` | `assert_true grep -q "x" "$file"` |
| `refute grep -q "x" "$file"` | `assert_false grep -q "x" "$file"` |

bashunit takes the expected value first. bats-assert takes it last in `assert_equal` and `assert_regex`.

### bats-file

| bats | bashunit |
|---|---|
| `assert_exists "$path"` | `assert_true [ -e "$path" ]` |
| `assert_file_exists "$file"` | `assert_file_exists "$file"` |
| `assert_dir_exists "$folder"` | `assert_directory_exists "$folder"` |
| `assert_file_contains "$file" "text"` | `assert_file_contains "$file" "text"` |
| `assert_file_executable "$file"` | `assert_is_file_executable "$file"` |
| `assert_file_not_empty "$file"` | `assert_is_file_not_empty "$file"` |
| `assert_file_permission 644 "$file"` | `assert_file_permissions 644 "$file"` |
| `assert_symlink_to "$file" "$link"` | `assert_symlink_to "$file" "$link"` |
| `assert_files_equal "$a" "$b"` | `assert_files_equals "$a" "$b"` |
| `dir="$(temp_make)"` | `dir="$(bashunit::temp_dir)"` |

The script removes `temp_del`, because bashunit deletes its temporary folders itself. Two assertions keep their name but work differently: in bashunit, `assert_file_contains` looks for plain text instead of a regular expression, and `assert_symlink_to` compares the path in the link without following it.

### Variables

| bats | bashunit |
|---|---|
| `$BATS_TEST_DIRNAME` | `$TEST_DIRNAME`, which the converted file sets with [`bashunit::current_dir`](/globals#bashunit-current-dir) |
| `$BATS_TEST_TMPDIR` | `$TEST_TMPDIR`, set in `set_up` with `bashunit::temp_dir` |
| `$BATS_FILE_TMPDIR` | `$FILE_TMPDIR`, set in `set_up_before_script` with `bashunit::temp_dir` |
| `$BATS_TMPDIR` | `${TMPDIR:-/tmp}` |

bashunit deletes its temporary folders after the test, or after the file.

### Command line

| bats | bashunit |
|---|---|
| `bats test` | `bashunit test`, always with the subfolders |
| `--jobs 4` | `--parallel --jobs 4` |
| `--filter 'user.*login'` | `--filter 'user*login'`, a part of the function name |
| `--negative-filter 'login'` | `--exclude-filter 'login'` |
| `--filter-tags 'api,!slow'` | `--tag 'api&&!slow'` |
| `--filter-status failed` | `--rerun-failed` |
| `--abort` | `--stop-on-failure` |
| `--count` | `--list`, which prints the tests |
| `--formatter tap` | `--output tap` |
| `--report-formatter junit --output reports` | `--report-junit reports/junit.xml` |
| `--trace` | `--debug` |
| `BATS_TEST_RETRIES=2` | `--retry 2`, or `# @retry 2` above a test |
| `BATS_TEST_TIMEOUT=5` | `--test-timeout 5`, or `# @timeout 5` above a test |

## What behaves differently

- **A test goes on after a command that fails.** Only the line `# bashunit: errexit` at the top of a file ends its tests there. The script adds it to each converted file. See [Stop a test at a failing command](/test-files#stop-a-test-at-a-failing-command).
- **Code outside of functions runs once per file.** bats reads the file again for each test. Move what each test needs into `set_up`.
- **Tests see what `set_up_before_script` changes.** This includes the current folder and all variables. In bats, tests see only the exported variables of `setup_file`.
- **All test files share one shell.** A variable that one file sets at its top is still set in the next file, so `MODE="${MODE:-fast}"` can keep a value from there. A test cannot change variables for other tests, as in bats.
- **The name of a test comes from its function.** `add: saves the note` becomes `Add saves the note`. For other text, call [`bashunit::set_test_title`](/test-files#custom-test-titles) in the test.
- **`assert_matches` looks at each line.** `^` and `$` stand for the start and the end of each line, and a blank also matches the end of a line. In bats, they stand for those of the whole text.
- **A test that calls `exit 0` passes.** In bats, it fails because it did not reach its end.
- **A test without an assertion is reported as "Risky".** It still passes. To check that a command succeeds, write `assert_true mkdir "$dir"`.
- **`assert_same 3 "$count"` compares text.** `[ "$count" -eq 3 ]` ignores spaces, which `wc -l` prints on macOS. Use `$((count))` in this case.
- **`set -e` inside a function has no effect in the converted `run`, from Bash 4 on.** bats respects it since 1.14. When a function under test uses it, write `set +e; output=$(deploy 2>&1); status=$?; set -e` in the test.
- **`echo "text" >&3` becomes `echo "text" >&2`.** bats prints it at once. bashunit shows the output of a test when it fails.
- **Scripts that a test starts do not see `$TEST_TMPDIR`.** bats exports `$BATS_TEST_TMPDIR`. The script adds `export` when a command of the test needs it, as in `bash -c 'ls "$BATS_TEST_TMPDIR"'`. Add it yourself when one of your own scripts reads the variable.

The script also adds `bashunit::assert_once` to functions named `assert_…`, so that each call counts as [one assertion](/custom-asserts#composing-with-existing-assertions).

## Comparison

The table compares bats-core 1.14.0, bats-support 0.3.0, bats-assert 2.2.4 and bats-file 0.4.0 with this version of bashunit. They were the current versions in December 2026.

| | bats | bashunit |
|---|---|---|
| Bash versions | [3.2 and newer](https://bats-core.readthedocs.io/en/stable/support-matrix.html) | 3.0 and newer |
| Test names | any text | function names, or [a title](/test-files#custom-test-titles) that the test sets |
| Assertions | [three more libraries](https://bats-core.readthedocs.io/en/stable/writing-tests.html#libraries-and-add-ons) | [built in](/assertions) |
| Mocks and spies | no, other projects have them | [built in](/test-doubles) |
| One test with many inputs | [tests registered by code](https://bats-core.readthedocs.io/en/stable/writing-tests.html#dynamic-test-registration-via-bats-test-function) | [data providers](/data-providers) |
| Snapshots | no | [yes](/snapshots) |
| Code coverage | no | [yes](/coverage) |
| Parallel tests | [yes, needs GNU parallel or rush](https://bats-core.readthedocs.io/en/stable/usage.html#parallel-execution) | [yes](/command-line#parallel) |
| Parts of a suite on several machines | no | [`--shard`](/command-line#test-options) |
| Run again after each change | no | [`--watch`](/command-line#watch-mode) |
| Random order | no | [`--random-order`](/command-line#test-options) |
| Benchmarks | no | [yes](/benchmarks) |
| Reports | TAP, JUnit | TAP, JUnit, JSON, HTML, Markdown, [GitHub annotations](/command-line#github-actions-annotations) |
| Your own output format | [yes](https://bats-core.readthedocs.io/en/stable/usage.html) | no |
| Hook before the whole suite | [`setup_suite`](https://bats-core.readthedocs.io/en/stable/writing-tests.html#setup-and-teardown-pre-and-post-test-hooks) | a [bootstrap file](/configuration#bootstrap) |
| Hook after the whole suite | `teardown_suite` | no |
| Hook for failed tests only | [`bats::on_failure`](https://bats-core.readthedocs.io/en/stable/writing-tests.html#bats-on-failure-hook) | no |
| Run only marked tests | [`bats:focus`](https://bats-core.readthedocs.io/en/stable/writing-tests.html#focusing-on-tests-with-bats-focus-tag) | no, use `--filter` or `--id` |
| Standard error in its own variable | `run --separate-stderr` | no, [`assert_exec`](/assertions#assert-exec) checks it |
| Each file in its own process | yes | no, all files share one shell |

bats is also older and has more users, so you find more answers and more tools for it.
