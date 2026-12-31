---
description: "How bashunit discovers test files and functions, sets test titles, and runs setup and cleanup hooks."
---

# Test files

bashunit discovers tests by file and function names. Lifecycle hooks handle setup and cleanup.

## Test file names

Pass a directory to run all files ending in `test.sh` or `test.bash` within it, including subdirectories.

When using wildcards, include the test-file suffix in the pattern (for example, `**/*test.sh` or `**/*test.bash`) to limit the initial search. This also separates tests from production code, [mocks](/test-doubles), stubs, and fixtures in shared directories.

## Test function names

Within each test file, bashunit runs functions whose names start with the literal lowercase prefix `test_`, including the underscore. For example:

::: code-group
```bash [Example]
function test_should_validate_an_ok_exit_code() { ... }
function test_getFunctionsToRun_with_filter_should_return_matching_functions { ... }
test_render_all_tests_passed_when_not_failed_tests() { ... }
```
:::

::: tip
All three Bash function forms are supported: `function name()`, `name()`, and `function name` without parentheses. Discovery uses the function name. After `test_`, it can have any character that Bash accepts, as in `test_año` or `test_with-dash`.
:::

::: warning
`test_` is matched literally, so `testRenderAllTests` (no underscore) and `TEST_upper`
(uppercase) are **auxiliary functions**, not tests. The same goes for hooks: `setUp` and
`teardown` do not run, only the [names below](#set-up-function) do.

A run of all tests ends with a list of such functions when the file does not use them:

```
There is 1 function that looks like a test or a hook, but does not run:

|tests/render_test.sh:12 testRenderAllTests: did you mean test_renderAllTests?
```

A function that the file calls, or code that it loads, is not listed. Neither is a helper such as `testdata_path`.
:::

## Custom test titles

By default, **bashunit** derives the name shown in reports from the test function name.
If you need a more descriptive title, you can override it inside the test using `bashunit::set_test_title`:

::: code-group
```bash [Example]
function test_handles_invalid_input() {
  bashunit::set_test_title "🔥 handles custom test names 🚀"
  # test logic...
}
```
:::

The provided title is used only for display purposes. The original function name is still
used internally, and custom titles are reset automatically after each test.

## Per-test annotations

`--test-timeout` and `--retry` are run-wide, but the need is usually per test:
one integration test needs 30 seconds while the other 400 stay strict. Write
the annotation in the comment block directly above the function, the same place
`# @tag` goes:

::: code-group
```bash [Example]
# @tag integration
# @timeout 30
# @retry 3
function test_slow_integration() {
  assert_successful_code "$(sync_with_the_api)"
}

# @skip needs a live database
function test_reads_from_the_database() {
  # never executed, not even set_up
  assert_not_empty "$(query "select 1")"
}
```
```[Output]
↷ Skipped: Reads from the database
    needs a live database
```
:::

| Annotation | Effect |
|---------------------|-------------------------------------------------------------|
| `@timeout <seconds>` | Overrides `--test-timeout` for this test, in both directions. `0` disables the timeout for this test even when the run sets one. |
| `@retry <n>`         | Overrides `--retry` for this test. |
| `@skip [reason]`     | Reports the test as skipped with the reason; the body, the hooks and the data provider never run. |

The association follows the `# @tag` rule: other comment lines keep the block
open, a **blank line breaks it**, and both `function test_x` and `test_x()`
definition styles are recognised. A value that is not a non-negative integer
up to 999999999 (`# @timeout abc`, `# @retry -1`) aborts the run with an error rather than
silently falling back to the default — the run would otherwise not be the one
the annotation asked for.

## Stop a test at a failing command

By default, a test goes on after a command that fails. The assertions and the last command decide whether it passes. With the line `# bashunit: errexit` at the top of a file, each test of this file ends at the first command or assertion that fails, as with `set -e`:

::: code-group
```bash [Example]
#!/usr/bin/env bash
# bashunit: errexit

function test_deploy() {
  cp config.example.json config.json
  ./deploy.sh config.json

  assert_file_exists release.txt
}
```
```[Output]
✗ Error: Deploy
    The command './deploy.sh config.json' failed with exit code 3
    at tests/deploy_test.sh:6
```
:::

[`--strict`](/command-line#strict-mode) does this for every file, and also fails a test for an unset variable and for a failing command in a pipe.

A hook, such as `set_up`, always ends at a command that fails. With `# bashunit: errexit`, it also ends at a failed assertion. Bash 3, which macOS has, does not notice a subshell that fails, so add a `return` there: `(cd app && make) || return`.

## `set_up` function

If defined, `set_up` runs before each test in the file. Use it to set variables or create files and directories the test needs.

::: code-group
```bash [Example]
function set_up() {
  touch temp_file.txt
}
```
:::

A [skip](/skipping-incomplete#skip-from-a-hook) in `set_up` skips the test.

## `tear_down` function

If defined, `tear_down` runs immediately after each test in the file. Use it to clean up resources or changes made by `set_up` or the test.

::: code-group
```bash [Example]
function tear_down() {
  rm temp_file.txt
}
```
:::

## `set_up_before_script` function

If defined, `set_up_before_script` runs once before the file's tests. Use it to load shared resources.

During test execution, bashunit displays the hook execution with its duration, right-aligned to match test output:

```
Running tests/example_test.sh
● set_up_before_script                                               2.03s
✓ Passed: test_example                                                 12ms
```

A failing command, a failed assertion or a non-zero function status makes `set_up_before_script` fail. bashunit reports the hook error, marks **every test in the file as failed** (they are included in the totals), and continues with the next test file. Watch out for a trailing `cmd && var=value` guard: when `cmd` fails, the guard is the hook's return value. The rest of the suite always runs, and the failure is attributed to the hook rather than surfacing as mysterious individual test errors. `tear_down_after_script` still runs, so it can release resources acquired before the setup failure. Because setup may be only partially complete, guard optional state in teardown, for example `[ -n "${RESOURCE:-}" ] && rm -f "$RESOURCE"`.

Calling `exit` is different, see [Scripts that call `exit`](#scripts-that-call-exit).

If you want a missing optional dependency to skip the tests instead of failing them, [skip them in the hook](/skipping-incomplete#skip-from-a-hook), for example with `bashunit::skip_unless_command jq`.

::: code-group
```bash [Example]
function set_up_before_script() {
  open_database_connection
}
```
:::

### Scripts that call `exit`

A test file and its `set_up_before_script` run in the same shell as the rest of the suite, so an `exit` there ends the whole run. This also happens when the script you source calls `exit`. bashunit then stops, names the file and exits with an error, because the remaining tests never ran.

Guard the script's entry point, so that sourcing it only defines its functions:

```bash [src/deploy.sh]
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
```

To leave a test file early without an error, use `return`. A run that finds no tests at all still fails, so if no other file runs, skip the tests in `set_up_before_script` instead.

`tear_down_after_script` does not run after an `exit` in `set_up_before_script`. Release what the hook acquired before you call it.

## `tear_down_after_script` function

If defined, `tear_down_after_script` runs once after the file finishes, including when `set_up_before_script` fails and prevents the tests from running. Use it to delete temporary files or release shared resources.

An interrupted run (Ctrl-C, SIGTERM, or SIGHUP) still runs `tear_down` and `tear_down_after_script` and exits with status 1. What the file has started, such as a server, still runs at that time, so the hook can stop it as usual. After two seconds, or when the hook has ended, the run stops what is left of it.

On interruption, per-test teardown gets a two-second grace period before any remaining test processes are stopped.

Like `set_up_before_script`, the execution is displayed with its duration:

```
✓ Passed: test_example                                                 12ms
● tear_down_after_script                                             1.05s

Tests:      1 passed, 1 total
```

Failures inside `tear_down_after_script` are also surfaced as dedicated errors after the final test output so cleanup problems (for example, missing tools or permissions) are visible in the run summary.

::: code-group
```bash [Example]
function tear_down_after_script() {
  close_database_connection
}
```
:::

## Where a failure happened

The `at <file>:<line>` line under a failure names the line that failed, in the test or in a hook such as `set_up`. When the failing assertion sits in a helper function, one more line names the helper and the assertion's line inside it:

```[Output]
✗ Failed: Login works
    Expected '200'
    but got  '500'
    at tests/login_test.sh:12
    in check_logged_in at tests/helpers.sh:4
```

A custom assertion whose name starts with `assert` counts as the assertion, not as a helper. The `1) <file>:<line>` header in the failure summary, and the `line` field in reports and annotations, keep the line where the test function is defined.

A [shell error](#shell-errors-in-a-test) names the line that caused it, which can be in a hook or in a script that the test calls:

```[Output]
✗ Error: Deploy
    kubectl: command not found
    at src/deploy.sh:14
```

With `bashunit::assert_once`, the footer names the first failure the custom assertion absorbed.

For an assertion split over several lines with `\`, Bash 3 names one of its later lines and Bash 4 and newer name the first one. Keep an assertion on one line when a snapshot records its failure.

## Assertions in a loop or a subshell

Bash runs the loop behind a pipe in a subshell, a copy of the shell that ends with the loop. The assertions of a test or a hook also count in there, in `( ... )` and in a background job that the test waits for:

```bash
function test_every_script_is_executable() {
  find bin -type f | while read -r file; do
    assert_is_file_executable "$file"
  done
}
```

After a failure in a subshell, the test goes on with the assertions behind it.

An assertion does not count when something takes its output, as in `$(assert_same 1 2)`, `( ... ) >log.txt` or `{ ...; } | sort`. This way a test can look at the text of a failure. For your own assertions, use [`assert_assertion_fails`](/custom-asserts#testing-your-custom-assertions).

A subshell cannot change the variables of the test. When the lines behind the loop need them, redirect the input and leave out the pipe: `while read -r file; do ...; done < <(find bin -type f)`.

## Shell errors in a test

A test fails when the shell reports an error while it runs, such as a missing command or file. It does so even when the test goes on and its assertions pass:

```bash
function test_report() {
  crate_report "$file"        # typo: "command not found"
  assert_file_exists "$file"  # passes, the file was already there
}
```

This includes `set_up`, `tear_down`, and the scripts and functions that they or the test call. Errors that a program reports itself, such as `cat: config.json: No such file or directory`, do not count.

To test a shell error on purpose, capture or silence it. Do not print the captured text, because then it counts again:

```bash
function test_missing_config() {
  local output status=0
  output="$(./deploy.sh missing.conf 2>&1)" || status=$?

  assert_same 1 "$status"
  assert_contains "missing.conf" "$output"
}
```

## Errors while a test file loads

If a test file contains a Bash syntax error, **bashunit** records a failing
test for that file instead of silently skipping the remaining tests. The exact
error message from Bash (including file path and line number) is shown in the
summary, and the suite exits with a non-zero status.

The same goes for a command outside of any function that fails with a shell error, for
example when the file sources a script that does not exist. An error that the file handles
does not count, it is only shown:

```bash
source ./optional.sh || true
CORES="$(nproc || echo 2)"
```

An error in the middle of a function or in front of a `|` is only shown as well, and so
is every error after the file sets its own `ERR` trap.

A test whose [data provider](/data-providers) runs into a shell error fails as well,
because its rows can be incomplete. For providers the rule is the one for tests: also an
error that the code handles counts, unless you silence it, for example with `2>/dev/null`.

```
Running tests/example_test.sh
✗ Error: Cannot load the file
    syntax error near unexpected token `fi'
    at tests/example_test.sh:10
    Output:
      tests/example_test.sh: line 10: `  fi'

Tests:      1 failed, 1 total
Some tests failed
```

## Related

- [Command line](/command-line) — discover and run test files from the terminal
- [Configuration](/configuration) — set the default test path and bootstrap file
- [Assertions](/assertions) — assertions to use inside your test functions
- [Common patterns](/common-patterns) — real-world testing patterns
