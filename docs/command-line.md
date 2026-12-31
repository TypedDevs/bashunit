---
description: "bashunit command-line reference: every CLI flag and option to run, filter, parallelize, and report your bash tests from the terminal."
---

# Command line

**bashunit** uses a subcommand-based CLI. Each command has its own options and behavior.

## Quick Reference

```bash
bashunit test [path] [options]    # Run tests (default)
bashunit bench [path] [options]   # Run benchmarks
bashunit watch [path] [options]   # Watch files, re-run tests on change
bashunit assert <fn> <args>       # Run standalone assertion
bashunit doc [options] [filter]   # Show assertion documentation
bashunit init [dir]               # Initialize test directory
bashunit upgrade                  # Upgrade to latest version
bashunit --help                   # Show help
bashunit --version                # Show version
```

## Argument Notation

| Syntax   | Meaning                                  |
|----------|------------------------------------------|
| `<arg>`  | Required - must be provided              |
| `[arg]`  | Optional - can be omitted (uses default) |

## test

> `bashunit test [path] [options]`
> `bashunit [path] [options]`

Run test files. This is the default command - you can omit `test` for convenience.

::: code-group
```bash [Examples]
# Run the test at a line
bashunit test tests/login_test.sh:12

# Preview a selection
bashunit test --list --filter login tests/

# Replay failures from the previous run
bashunit test --rerun-failed

# Print execution results as JSON
bashunit test --output json tests/

# Run all tests in directory
bashunit test tests/

# Shorthand (same as above)
bashunit tests/

# Run specific test file
bashunit test tests/unit/example_test.sh

# Run with filter
bashunit test tests/ --filter "user"

# Run with options
bashunit test tests/ --parallel --simple
```
:::

A missing path reports an error naming the path, and a similar one if there is any. An existing directory with no tests reports `No tests found`:

```
$ bashunit tsets/
Error: no such path: 'tsets/', did you mean 'tests'?

$ bashunit tests/without_any_test/
 No tests found
```

An empty selection reports `No tests found` and exits non-zero. This includes a directory with no test files, a `--filter` or `--tag` matching nothing, an empty `--shard`, and `--changed` with no changes. A pattern the shell left unexpanded (`tests/zz*_test.sh`) also counts as an empty selection. A missing literal path is reported before any tests run.

A path that selects nothing never falls back to
[`BASHUNIT_DEFAULT_PATH`](#environment-bootstrap): `bashunit empty_dir/` reports
`No tests found` rather than quietly running the default suite.

### Allowing an empty run

Use `--pass-with-no-tests` when an empty run is expected, such as a CI matrix with empty shards or a changed-files run with no changed tests:

```bash
bashunit --pass-with-no-tests --shard 4/4 tests/
```

The run still reports `No tests found`, but exits successfully. Set the flag only on runs that may be empty. Setting `BASHUNIT_PASS_WITH_NO_TESTS` globally can hide a suite that unexpectedly stops running tests.

A missing literal path still fails with an error naming the path.

### Test Options

<!-- BEGIN GENERATED test flags -->
| Option | Description |
|--------|-------------|
| `--id <path::function>` | Run one exact function and all its provider rows |
| `-f, --filter <name>` | Only run matching test functions |
| `--exclude-filter <name>` | Skip matching functions (repeatable) |
| `--suite <name>` | Use `[suite:<name>]` from `.bashunitrc` (repeatable) |
| `--list-suites` | Print the suites in .bashunitrc and exit |
| `--tag <expr>` | Match `@tag` expressions (repeatable, OR logic). Supports `a&&b` (AND) and `!a` (NOT) |
| `--exclude-tag <name>` | Skip matching `@tag` values (repeatable). Exclusions win over inclusions. |
| `--rerun-failed` | Replay failures saved in `.bashunit/last-failed` |
| `--changed [<ref>]` | Select test files changed since `<ref>` (default: `origin/HEAD`, then `HEAD`) |
| `--list, --dry-run` | Print selected tests without running them |
| `--list-format <fmt>` | List as `text` (default) or `json`. Also accepts `--list --output json` |
| `--list-tags` | Print selected tags, one per line, then exit |
| `--shard <i>/<n>` | Run shard i of n (split the suite across runners) |
| `-p, --parallel` | Run tests in parallel (unlimited concurrency) |
| `-j, --jobs <N\|auto>` | Run up to N parallel jobs (auto = CPU cores) |
| `--no-parallel` | Run tests sequentially |
| `-R, --run-all` | Run all assertions after a failure |
| `-S, --stop-on-failure` | Stop on the first failure |
| `--pass-with-no-tests` | Exit 0 when the run selects no tests |
| `--test-timeout <seconds>` | Fail tests taking longer than N seconds (0 = off) |
| `--retry <n>` | Retry failed tests up to N times (0 = off) |
| `--repeat <n>` | Run each test N times, failing if any run fails |
| `--order-by <mode>` | Order by `defined` (default), `defects` or `random`. Defects puts the previous run's failures first. |
| `--random-order` | Randomize test execution order |
| `--seed <n>` | Seed the shuffle (reproducible); implies `--random-order` |
| `--strict` | Enable strict shell mode (`set -euo pipefail`) |
| `--sandbox` | Fail unmocked external commands |
| `--sandbox-allow <cmd,...>` | Allow commands in the sandbox (repeatable) |
| `--fail-on-risky` | Fail tests that have no assertions |
| `--fail-on-flaky` | Fail tests that pass only after a retry |
| `-w, --watch` | Watch for changes and re-run tests |
| `--output <format>` | Stdout format: `text` (default), `tap`, `json` or `junit` |
| `-s, --simple` | Show dots |
| `--detailed` | Show detailed output (default) |
| `--failures-only` | Only show failures |
| `--show-skipped` | Show the skipped tests summary |
| `--show-incomplete` | Show the incomplete tests summary |
| `--show-output` | Show test output on failure (default: enabled) |
| `--no-output-on-failure` | Hide test output on failure |
| `--no-progress` | Hide real-time progress, show final results |
| `--no-output` | Suppress all output |
| `--no-color` | Disable colors (honors `NO_COLOR`) |
| `-vvv, --verbose` | Show execution details |
| `--debug [file]` | Enable shell debug mode |
| `--profile` | Show the slowest tests. Count: `BASHUNIT_PROFILE_COUNT` (default: 10) |
| `--log-junit, --report-junit <file>` | Write a JUnit XML report |
| `--log-gha <file>` | Write GitHub Actions annotations to a file |
| `--gha-annotations <mode>` | Annotate stdout: `auto` (default), `always` or `never`. Auto enables annotations in GitHub Actions. |
| `-r, --report-html <file>` | Write an HTML report |
| `--report-tap <file>` | Write a TAP version 13 report |
| `--report-json <file>` | Write a JSON report |
| `--report-md <file>` | Write a Markdown summary (auto-appended to `$GITHUB_STEP_SUMMARY`) |
| `-u, --snapshot-update` | Rewrite snapshots (combine with `--filter`) |
| `--no-snapshot-create` | Fail on missing snapshots (for CI) |
| `--snapshot-report-unused` | List unused snapshots (requires a full run) |
| `--snapshot-prune` | Delete unused snapshots (requires a full run) |
| `--coverage` | Enable code coverage tracking, see [Coverage](#coverage) |
| `--coverage-paths <paths>` | Source paths to track (default: auto-discover) |
| `--coverage-exclude <pats>` | Patterns to exclude (comma-separated) |
| `--coverage-report [file]` | Write LCOV (default: `coverage/lcov.info`) |
| `--coverage-report-html [dir]` | Write HTML (default: `coverage/html`) |
| `--coverage-report-cobertura [file]` | Write Cobertura XML for GitLab/Azure/Jenkins (default: `coverage/cobertura.xml`) |
| `--coverage-min <pct>` | Fail if coverage is below this percentage |
| `--coverage-diff <ref>` | Report coverage of lines changed since ref |
| `--no-coverage-report` | Disable file output, report to the console |
| `-e, --env, --boot <file>` | Load an env/bootstrap file (supports arguments) |
| `--skip-env-file` | Ignore the settings in `.env` and `.bashunitrc` |
| `-l, --login` | Run tests in a login shell |
| `-h, --help` | Show this help message |
| `-a, --assert <fn> <args>` | Run a standalone assert function (deprecated: use [`bashunit assert`](#assert)) |
<!-- END GENERATED test flags -->

A long option takes its value as the next argument or behind `=`: `--filter login` and `--filter=login` are the same. For `--changed` and `--debug`, whose value is optional, `=` is safer: `--changed main` runs the folder `main` if there is one, `--changed=main` always means the git ref.

`--stop-on-failure` still writes requested reports and `.bashunit/last-failed` for the tests that ran.

### Debug tracing

`--debug` enables shell tracing. The next argument is used as a trace file only when it names a path that does not exist and does not start with `-`. Existing files and directories remain test paths and are not overwritten.

```bash
./bashunit --debug tests/example_test.sh
./bashunit --debug tests/
./bashunit --debug trace.log tests/
```

Use a new filename to write a trace file. With no filename, tracing goes to the terminal.

### Standalone Assert

> `bashunit test -a|--assert function "arg1" "arg2"`

::: warning Deprecated
Use the [`assert` subcommand](#assert) instead. This form still works and prints a
deprecation notice on stderr.
:::

Run a core assert function standalone without a test context.

::: code-group
```bash [Example]
bashunit test --assert equals "foo" "bar"
```
```[Output]
Deprecated: `bashunit test --assert`. Use `bashunit assert` instead.
✗ Failed: assert equals
    Expected 'foo'
    but got  'bar'
```
:::

### Filter

> `bashunit test -f|--filter "test name"`

Run only tests matching the given name.

::: code-group
```bash [Example]
bashunit test tests/ --filter "user_login"
```
:::

The match is against the **function name**, case-sensitively — not the humanized
title the report prints. So the title `✓ Passed: User login` belongs to
`test_user_login`, and `--filter "User login"` selects nothing. A filter that
matches no test says so and names the test it most likely meant:

```
 No tests found
No test matches 'User login'. Filters match the function name, not the title: did you mean 'test_user_login'?
```

### Exclude filter

> `bashunit test --exclude-filter "name"`

Skip tests whose name matches — the name-based counterpart of
[`--exclude-tag`](#tags), for when you want to drop a handful of tests without
tagging them first.

```bash
bashunit test tests/ --exclude-filter "slow_network"
bashunit test tests/ --exclude-filter "slow" --exclude-filter "flaky"  # OR
bashunit test tests/ --filter user --exclude-filter admin              # user, not admin
```

Matching is identical to `--filter`, the flag is repeatable (a test is skipped
if it matches **any** value), and exclusion wins when a name matches both — the
same precedence `--exclude-tag` has over `--tag`.

Each flag value is one filter, so a comma in a function name remains literal.
Repeat the flag to exclude several names:

```bash
bashunit test tests/ --exclude-filter 'test_a,{b}' --exclude-filter test_c
```

Excluded tests are **not** reported as skipped: they are never selected, so they
do not appear in the header count either.

### Tags

> `bashunit test --tag <name>`
> `bashunit test --exclude-tag <name>`

Filter tests by `# @tag` annotations. Both flags are repeatable. `--tag` uses OR
logic across names; `--exclude-tag` wins when a test matches both.

::: code-group
```bash [Annotate tests]
# @tags integration        # applies to every test in this file

# @tag slow
function test_heavy_computation() {
  ...
}

# @tag api
function test_api_call() {
  ...
}
```
```bash [Run by tag]
bashunit test tests/ --tag slow
bashunit test tests/ --tag slow --tag integration
bashunit test tests/ --exclude-tag integration
```
:::

A tag exists only where someone wrote it, and nothing lists the ones in use, so
a `--tag` that selects nothing names the tags the run actually saw:

```
 No tests found
No test matches tag 'integraton'. Tags in the selected files: integration,slow.
```

When no test carries a tag at all, it says that instead — a different mistake:

```
No test matches tag 'anything'. No test in the selected files carries a '# @tag'.
```

#### File-level tags

`# @tags <list>` applies every name in the list to **all** tests in that file,
so tagging a whole suite no longer means repeating `# @tag` above each function.
It may appear anywhere at top level, and unions with per-function `# @tag`
(a name carried at both levels is not duplicated).

Note the plural: `# @tags a b` is a space-separated list applying to the file,
while `# @tag a b` is a single tag literally named `a b` applying to the next
function.

#### Tag expressions

A single `--tag` value can combine terms with `&&` (AND) and `!` (NOT):

```bash
bashunit test tests/ --tag 'slow&&db'      # both tags
bashunit test tests/ --tag '!slow'         # everything except slow
bashunit test tests/ --tag 'db&&!slow'     # db, but not slow
```

Repeating the flag still means OR *between* expressions, so existing usage is
unchanged:

```bash
bashunit test tests/ --tag 'db&&slow' --tag api   # (db AND slow) OR api
```

`!` matches untagged tests too — `--tag '!slow'` selects a test with no tags at
all. `--exclude-tag` continues to win over any expression match.

A malformed expression (`'a&&'`, `'&&'`, a bare `'!'`) is rejected with an error
and a non-zero exit, rather than silently selecting nothing — or, in the case of
a trailing `&&`, silently behaving like the term before it.

Use [`--list`](#list) to check what an expression actually selects:

```bash
bashunit --list --tag 'db&&!slow' tests/
```

…and [`--list-tags`](#list-tags) to see which tag names exist in the first place.

### Sandbox

> `bashunit test --sandbox [--sandbox-allow <cmd,...>]`

Fails any test that reaches an external command it did not mock, so a typo in a
mock name shows up as a failure instead of a real network call. Builtins and
the commands bashunit itself needs are unaffected. Full description in
[test doubles](/test-doubles#sandbox-mode).

```bash
bashunit tests/ --sandbox
bashunit tests/ --sandbox --sandbox-allow curl,jq
```

### Suites

> `bashunit test --suite <name>`
> `bashunit test --list-suites`

A project with several tiers of tests can name them in `.bashunitrc` instead of
keeping the paths and their flags in a Makefile. See
[named suites](/configuration#named-suites) for the file syntax.

```bash
bashunit --suite unit                 # that suite's paths, with its options
bashunit --suite unit --suite e2e     # the union of both
bashunit --list-suites                # print the defined names, exit 0
```

Precedence, from strongest: **CLI flags → suite settings → global
`.bashunitrc` settings → `.env` → built-in defaults.** A suite's options are
placed before the ones you type, so `--suite unit --no-parallel` runs
sequentially even when the suite asks for `parallel = true`. In the same way an
explicit path argument **replaces** the suite's `paths`, keeping its options:

```bash
bashunit --suite unit tests/unit/assert/basic_test.sh
```

Option values such as `probe` in `--filter probe` or `HEAD` in
`--changed HEAD` leave the suite's paths in place.

An unknown name exits non-zero and lists the defined suites; a suite section
that is not `key = value` exits non-zero quoting the offending line.

### Output format

> `bashunit test --output <format>`

Send the report to **stdout** in a machine-readable format instead of the
human-readable console rendering. Supported values:

- `text` — the default console rendering, identical to passing no flag.
- `tap` — [TAP version 13](https://testanything.org/tap-version-13-specification.html) for CI/CD integrations.
- `json` — the same document [`--report-json`](#reports) writes to a file.
- `junit` — the same JUnit XML [`--report-junit`](#reports) writes to a file.

For every format but `text` the header, progress, summary, coverage table and
slowest-tests table are suppressed, so stdout holds nothing but the report and
can be piped straight into a parser. Diagnostics, and what a file prints while
it loads, go to stderr. The exit code is the one the run would produce anyway.

`--output` and the file reporters (`--report-json`, `--report-junit`) are
independent: asking for both in the same run prints the document **and** writes
the file.

::: code-group
```bash [JSON]
bashunit tests/ --output json | jq '.tests[] | select(.status == "failed") | .name'
```
```bash [JUnit]
bashunit tests/ --output junit > report.xml
```
```bash [Both sinks]
bashunit tests/ --output json --report-json report.json | jq '.summary'
```
:::

For `tap`, the `TAP version 13` header comes first, each test file is announced via a
`# <path>` diagnostic line, each test emits one `ok <n> - <name>` or
`not ok <n> - <name>` line when it ends, and the `1..N` plan line closes the report. A
failed test adds a YAML block with the `message` and, if it printed something, the
`output`. In a [parallel](#parallel) run, the tests end in any order, so the report comes
at the end of the run. It is the same that `--report-tap` writes. With
[`prove`](https://perldoc.perl.org/prove), it looks like this:
`prove -e 'bashunit --output tap' tests/*_test.sh`.

::: code-group
```bash [Example]
bashunit test tests/ --output tap
```
```[Output]
TAP version 13
# tests/example_test.sh
ok 1 - Should validate input
not ok 2 - Should handle errors
  ---
  message: |
    Expected 'foo'
    but got  'bar'
    at tests/example_test.sh:9
  ...

1..2
```
:::

### Watch mode

> `bashunit test -w|--watch`

Watch the test path (plus `src/` if present) and re-run tests when files change.
The `-w`/`--watch` flag uses a lightweight **checksum polling loop** that works
on any system — no external tools required.

::: code-group
```bash [Example]
bashunit test tests/ --watch
```
:::

::: tip
For file-event-driven watching (no polling), use the dedicated
[`watch`](#watch) subcommand, which relies on `inotifywait` (Linux) or
`fswatch` (macOS).
:::

### Environment / Bootstrap

> `bashunit test -e|--env|--boot <file>`
> `bashunit test --env "file arg1 arg2"`

Load a custom environment or bootstrap file before running tests.

::: code-group
```bash [Basic usage]
bashunit test --env tests/bootstrap.sh tests/
```
```bash [With arguments]
# Pass arguments to the bootstrap file
bashunit test --env "tests/bootstrap.sh staging verbose" tests/
```
:::

Arguments are available as positional parameters (`$1`, `$2`, etc.) in your bootstrap script:

```bash
#!/usr/bin/env bash
# tests/bootstrap.sh
ENVIRONMENT="${1:-production}"
VERBOSE="${2:-false}"

export API_URL="https://${ENVIRONMENT}.api.example.com"
```

You can also set arguments via environment variable:

```bash
BASHUNIT_BOOTSTRAP_ARGS="staging verbose" bashunit test tests/
```

See [Configuration: Bootstrap](/configuration#bootstrap) for more details.

### Exact test ID

Copy the rerun command from a failure summary, or pass a test's JSON `id` as one argument to `--id`. Run it from the same directory as the original command.

```bash
bashunit test --id 'tests/login_test.sh::test_login'
```

This runs only `test_login` in that file, including all its data-provider rows. Add `--list` to preview the selection. A missing function follows the usual empty-selection policy. The ID supplies the test file path. In the function part of an ID, `%25` represents `%` and `%3A` represents `:`, so namespaced functions can be replayed even when a filename contains `::`.

### Inline Filter Syntax

You can also specify a filter directly in the file path using `::` or `:line` syntax:

**Run a specific test by function name:**
> `bashunit test path::function_name`

::: code-group
```bash [Function name filter]
bashunit test tests/unit/example_test.sh::test_user_login
```
```bash [Partial match]
# Runs all tests containing "user" in their name
bashunit test tests/unit/example_test.sh::user
```
:::

**Run the test at a specific line number:**
> `bashunit test path:line_number`

This is useful when jumping to a test from your editor or IDE.

::: code-group
```bash [Example]
bashunit test tests/unit/example_test.sh:42
```
:::

::: tip
The line number syntax finds the test function that contains the specified line. If the line is before any test function, an error is shown.
:::

**Run several tests at once:**

::: code-group
```bash [Example]
bashunit test tests/login_test.sh::test_user_login tests/cart_test.sh:42 tests/unit
```
:::

Each path selects from its own files. A file that several paths name runs once, with all the tests that they select. The run fails when a name matches no test, so a typo cannot hide behind the other tests. With [`--filter`](#filter), a test has to match both.

### Parallel

> `bashunit test -p|--parallel`
> `bashunit test --no-parallel`

Run tests in parallel or sequentially. Sequential is the default.

In parallel mode, both test files and individual test functions run concurrently
for maximum performance.

::: info
Parallel mode works on **Linux**, **macOS** and **Windows**. On other systems, such as
FreeBSD, bashunit is not tested, so it prints a warning and runs the tests one after another.
:::

::: tip Opt-out of test-level parallelism
If a test file has shared state or race conditions, you can disable test-level
parallelism by adding this directive as the second line:

```bash
#!/usr/bin/env bash
# bashunit: no-parallel-tests

function test_with_shared_state() {
  # This test will not run in parallel with others in this file
}
```

The file will still run in parallel with other files, but tests within it will
run sequentially.
:::

### Jobs

> `bashunit test -j|--jobs <N|auto>`

Run tests in parallel with a maximum of N concurrent jobs. This implicitly
enables parallel mode.

Use this to limit CPU usage on CI or machines with constrained resources.
Pass `auto` to cap concurrency at the number of detected CPU cores.

::: code-group
```bash [Example]
bashunit test tests/ --jobs 4
bashunit test tests/ --jobs auto
```
:::

::: tip
`--jobs 0` (the default) means unlimited concurrency, which is equivalent to
`--parallel`. `--jobs auto` caps at the detected CPU core count.
:::

### Output Style

> `bashunit test -s|--simple`
> `bashunit test --detailed`

Choose between simple (dots) or detailed output.

::: code-group
```bash [Simple]
bashunit test tests/ --simple
```
```[Output]
........
```
:::

::: code-group
```bash [Detailed]
bashunit test tests/ --detailed
```
```[Output]
Running tests/unit/example_test.sh
✓ Passed: Should validate input
✓ Passed: Should handle errors
```
:::

### Reports

Generate test reports in different formats:

::: code-group
```bash [JUnit XML]
bashunit test tests/ --log-junit results.xml
```
```bash [HTML Report]
bashunit test tests/ --report-html report.html
```
```bash [GitHub Actions]
# Nothing to configure: annotations are automatic on a runner.
bashunit test tests/
```
```bash [JSON]
bashunit test tests/ --report-json report.json
```
:::

The JUnit XML groups results into one `<testsuite>` per test file, each with its own counts, time and timestamp. Every `<testcase>` carries `classname` (the file path in dotted form, e.g. `tests.unit.assert.core_test`), `name` (with the values of its [data provider](/data-providers) row, if any), `file` and `time`; a failure's `message` attribute holds the first informative line of the real assertion message with the full text in the element body, and the test's captured output travels in `<system-out>`. The `message` of a `<skipped>` element is the reason of `bashunit::skip` or `bashunit::todo`. That is the shape Jenkins, GitLab, Azure and `dorny/test-reporter` group and de-duplicate by.

A report path that names an existing `.sh` or `.bash` file stops the run before any test. It almost always means the value was left out, as in `--report-json tests/a_test.sh`, and writing the report would overwrite the test.

### Markdown summary

> `bashunit test --report-md <file>`

Every other report format targets a machine. This one targets the page a
developer actually looks at first:

```markdown
## bashunit

❌ **3 failed**, 409 passed in 12.3s

| Result | Count |
|--------|-------|
| Passed | 409 |
| Failed | 3 |

## Failures

### Sums two numbers

`tests/math_test.sh:42`

```
✗ Failed: Sums two numbers
    Expected '4'
    but got  '5'
    at tests/math_test.sh:44
```
```

Inside GitHub Actions there is **nothing to configure**: with
`GITHUB_STEP_SUMMARY` set and no explicit path, the summary is appended to it
and renders on the job page. Appended, never written, because that file belongs
to the whole job and truncating it would discard the other steps' output. An
explicit `--report-md` path wins over the step summary.

The report always carries the verdict, a counts table and the failures with
their `file:line` and message. Two sections appear only when the data exists:
coverage percentage after a `--coverage` run, and the slowest tests under
[`--profile`](#profile).

Failure messages are ANSI-stripped and go inside a fence, so they render
verbatim. Test names are escaped, so a name containing `|`, `*`, `_` or a
backtick cannot break the table.

Like the annotations, only the outermost run writes the step summary: a nested
bashunit run inherits `GITHUB_STEP_SUMMARY` and would otherwise append its own
fixtures' results to the parent's job page.

### GitHub Actions annotations

Inside GitHub Actions, bashunit annotates failing tests on the pull request by
itself. No flag, no configuration:

```
::error file=tests/math_test.sh,line=42,title=Sums two numbers::✗ Failed: Sums two numbers%0A    Expected '4'%0A    but got  '5'%0A    at tests/math_test.sh:44
```

GitHub parses workflow commands from the **job log**, so the annotations go to
stdout. They carry the failing test's `file` and `line`, which is what puts them
on the right line of the "Files changed" tab: `::error` for failures, `::warning`
for risky and flaky tests, `::notice` for incomplete ones. Messages are
percent-encoded, so a multi-line failure stays a single annotation.

Detection is `GITHUB_ACTIONS=true`, and `--gha-annotations` overrides it:

| Mode | Behaviour |
|------|-----------|
| `auto` | On inside GitHub Actions, silent everywhere else. The default. |
| `always` | On everywhere, useful for another CI that understands the format |
| `never` | Off, including inside GitHub Actions |

```bash
bashunit test tests/ --gha-annotations never
```

`auto` also stays quiet under a machine `--output` format (`tap`, `json`,
`junit`), whose stdout an annotation line would corrupt.

The separate `--log-gha <file>` flag still writes the same workflow commands to a
file. It is independent of the stdout annotations, so using both does not
duplicate anything in the job log.


The `--report-json` flag writes machine-readable results for scripts, dashboards and bots. Strings are escaped in pure Bash, so no `jq` is needed to produce it. Its schema is:

```json
{
  "outcome": "tests_failed",
  "summary": { "total": 2, "passed": 1, "failed": 1, "skipped": 0, "incomplete": 0, "flaky": 0, "duration_ms": 8 },
  "tests": [
    { "id": "tests/math_test.sh::test_it_adds", "file": "tests/math_test.sh", "name": "It adds", "status": "passed", "duration_ms": 5, "failure_location": null, "retries": 0, "message": "" },
    { "id": "tests/math_test.sh::test_it_divides", "file": "tests/math_test.sh", "name": "It divides", "status": "failed", "duration_ms": 3, "failure_location": { "file": "tests/math_test.sh", "line": 12 }, "expected": "2", "actual": "3", "retries": 0, "message": "✗ Failed: It divides\n    Expected '2'\n    but got  '3'\n    at tests/math_test.sh:12" }
  ]
}
```

On a completed run, `outcome` is `passed`, `tests_failed`, or `no_tests_selected`. A failed coverage threshold also produces `tests_failed`, even when every test passed. An empty selection exits 1 by default and exits 0 with `--pass-with-no-tests`. The stdout and file reports use the same fields.

A failed row’s `failure_location` gives the test file and the line of the first failed assertion or of the shell error. For a helper, the line points to the call in the test body. The value is `null` when the line is unknown or in another file. The `message` of a shell error ends with its file and line, for example `kubectl: command not found (src/deploy.sh:14)`. When assertions of the test failed as well, they follow below it. For a skipped or incomplete test, it is the reason of `bashunit::skip` or `bashunit::todo`.

When the first failed assertion of a test compared two values, `expected` and `actual` hold them as they are, also with several lines. They belong to the line of `failure_location`, so they are missing when it is about another failure, such as one of `assert_contains` or a shell error.

If execution arguments are invalid, `--output json` writes an `invalid_arguments` outcome and a `diagnostic` string to stdout. The command also prints the diagnostic to stderr and exits 1.

`status` is one of `passed`, `failed`, `skipped`, `incomplete`, `flaky` (`snapshot` and `risky` are also emitted per test and counted as passed in the summary). The rows have the order of the files and their tests, also with `--parallel`.

### Show Output on Failure

> `bashunit test --show-output`
> `bashunit test --no-output-on-failure`

Control whether test output (stdout/stderr) is displayed when tests fail with runtime errors or assertion failures.

By default (`--show-output`), when a test fails due to a runtime error (command not found,
unbound variable, permission denied, etc.) or a failed assertion after the test printed
diagnostics, bashunit displays what else the test printed in an "Output:" section to help
debug the failure.

Use `--no-output-on-failure` to suppress this output.

::: code-group
```bash [Example]
bashunit test tests/ --no-output-on-failure
```
```[Output with --show-output (default)]
✗ Error: My test function
    my_command: command not found
    at tests/example_test.sh:5
    Output:
      Debug: Setting up test
      Running command: my_command
```
:::

### Profile

> `bashunit test --profile`

Report the slowest tests after a run. Each test's wall-clock duration is recorded
and, once the run finishes, the slowest ones are printed sorted from slowest to
fastest. Works in both sequential and parallel mode.

The number of entries shown defaults to `10` and can be changed with the
`BASHUNIT_PROFILE_COUNT` environment variable.

::: code-group
```bash [Example]
bashunit test tests/ --profile
```
```[Output]
Tests:      10 passed, 10 total
Assertions: 25 passed, 25 total

 All tests passed
Time taken: 1.60s

Slowest tests:
  1.20s  test_slow_database_query (tests/integration_test.sh)
  340ms  test_http_client_timeout (tests/http_test.sh)
  12ms   test_parse_config (tests/unit/config_test.sh)
```
```bash [Custom count]
BASHUNIT_PROFILE_COUNT=3 bashunit test tests/ --profile
```
:::

### Test Timeout

> `bashunit test --test-timeout <seconds>`

Abort an individual test if it runs longer than the given number of seconds and
report it as a failure, then continue with the remaining tests. This protects a
run from hanging forever on a blocked test — for example a mock that was never
given an implementation and waits on input that never arrives.

The timeout is **disabled by default** (`0`). It applies per test (set up and
tear down included) and is expressed in whole seconds. It needs no external
`timeout` command and works on Bash 3.0+ (including the default macOS Bash).

The report shows the last command that the test started, its line, and what the test
printed until then. When several lines of the function have the same command, it shows the
line where the test starts. Inside `( ... )`, Bash only knows the command before it.

::: code-group
```bash [Example]
bashunit test tests/ --test-timeout 5
```
```[Output]
✗ Error: Waits for the server
    Test timed out after 5s, last command: './wait_for_port.sh 8080'
    at tests/server_test.sh:12
    Output:
      starting the server

Tests:      1 passed, 1 failed, 2 total
```
:::

It can also be set via the `BASHUNIT_TEST_TIMEOUT` environment variable (see
[configuration](/configuration#test-timeout)).

### Retry

> `bashunit test --retry <n>`

Re-run a **failed** test up to `n` extra times and report it as passed if any
attempt passes; it only fails once every attempt has failed. This mitigates
flaky tests (timing, network or filesystem races) in CI without hiding a test
that is consistently broken.

Retry is **disabled by default** (`0`). A test that recovered on retry is
annotated so the flakiness stays visible, retries apply per test, and it works
together with `--parallel` and `--stop-on-failure` (a test that recovers on
retry does not trigger stop-on-failure).

::: code-group
```bash [Example]
bashunit test tests/ --retry 2
```
```[Output]
✓ Passed: A flaky test (retry 1/2)

Tests:      1 passed, 1 flaky, 1 total
```

A test that recovered on retry is counted as [flaky](#flaky-tests) as well as passed, so
the exit code stays `0` unless `--fail-on-flaky` is set.
:::

It can also be set via the `BASHUNIT_RETRY` environment variable (see
[configuration](/configuration#retry)).

### Random order

> `bashunit test --random-order [--seed <n>]`

Randomize the order in which test files and the tests within each file run, to
surface hidden inter-test coupling (leaked globals, shared temp files, ordering
dependencies). Disabled by default.

When enabled and no `--seed` is given, a seed is generated and printed in the
run header so a failing run can be replayed exactly with `--seed <n>`. The same
seed always produces the same order, and it composes with `--parallel`.

`--seed <n>` on its own is enough: a seed names an order and nothing else, so
giving one turns the random order on. Naming an order explicitly still wins, so
`--order-by defined --seed 42` runs in defined order.

::: code-group
```bash [Example]
bashunit test tests/ --random-order
```
```[Output]
Randomized with seed: 12345

# replay the exact same order:
bashunit test tests/ --seed 12345
```
:::

It can also be set via the `BASHUNIT_SEED` environment variable (see
[configuration](/configuration#random-order)).

### Shard

> `bashunit test --shard <index>/<total>`

Run a deterministic subset (shard) of the test files, so a large suite can be
split across parallel CI machines. `index` is 1-based (`1 <= index <= total`);
invalid input exits non-zero with an error. Files are assigned round-robin, so
the union of all shards is the full suite with no overlap. Composes with
`--parallel` (shard first on each runner, then parallelize the slice).

::: code-group
```bash [Split across 4 runners]
bashunit test tests/ --shard 1/4
bashunit test tests/ --shard 2/4
bashunit test tests/ --shard 3/4
bashunit test tests/ --shard 4/4
```
```yaml [GitHub Actions matrix]
strategy:
  matrix:
    shard: [1, 2, 3, 4]
steps:
  - run: ./bashunit tests/ --shard ${{ matrix.shard }}/4
```
:::

### Snapshot update

> `bashunit test -u|--snapshot-update`

Re-record snapshots: every snapshot assertion whose file already exists is
overwritten with the value this run produced, and reported as a recorded
snapshot instead of a pass. A missing snapshot is written as usual. This
includes default, named and ignore-colors snapshots.

Use it when an output change is deliberate. It replaces deleting snapshot files
by hand — the path is derived from the test file and function name, so a wrong
`rm` is easy and silent: a deleted snapshot is re-recorded on the next run and
never fails.

Scope it with `--filter` to re-record a single test:

```bash
./bashunit -u --filter "renders the header" tests/
```

`-u` is the same short form jest and vitest use for their own update flag, so
the reflex carries over.

Notes:

- A snapshot containing the placeholder (`::ignore::`, or
  `BASHUNIT_SNAPSHOT_PLACEHOLDER`) is **not** overwritten — the placeholder
  marks output the author chose not to pin, and rewriting would silently drop
  it. bashunit says so on stderr and compares as usual.
- Review the diff afterwards: this rewrites files, so `git diff` is what tells
  you the new output is the output you meant.

### Snapshot report unused

> `bashunit test --snapshot-report-unused`

Lists the snapshot files that no test resolved during the run — the ones left
behind when a test was renamed or deleted, since the filename is derived from
the test file and function name:

```
Unused snapshots (1), no test resolved them:
  tests/snapshots/header_test_sh.test_old_name.snapshot
Nothing was deleted. Delete them yourself once you have checked the tests are gone.
```

Nothing is removed, on purpose: a snapshot deleted by mistake is silently
re-recorded on the next run and never fails again, so an automatic cleanup could
turn a real assertion into one that asserts nothing.

The report only considers snapshots belonging to the test files the run
discovered, so running a single file or directory reports only that scope
instead of everything else in the same `snapshots/` directory. A run that
executes a *subset of the tests* in those files would still be misleading, so
the flag is refused alongside `--filter`, `--exclude-filter`, `--tag`, `--exclude-tag`, `--shard`,
`--rerun-failed` and `--changed`.

When no test files are selected, the run skips the unused snapshot report.

### Snapshot prune

> `bashunit test --snapshot-prune`

Deletes exactly what the report above lists, printing every path it removes.
It refuses the same partial runs, and additionally deletes nothing when a test
failed, was skipped or is incomplete: a test that stopped before the assertion never
resolved its snapshot either, so "unused" there can mean "not run".

When no test files are selected, pruning skips all snapshots and prints why.

See [snapshots](/snapshots#deleting-them).

### No snapshot create

> `bashunit test --no-snapshot-create`

Require every snapshot to exist already: a missing one fails the test instead of
being recorded, and the failure names the resolved path so you know what to
commit.

```
✗ Failed: Renders the header
    Expected './tests/snapshots/header_test_sh.test_renders_the_header.snapshot'
    to exist; record it with a run without '--no-snapshot-create'
```

This is the CI setting. By default a first run records the snapshot and passes,
so a snapshot that was never committed — or is gitignored, or was lost — is
re-created on the fly and CI stays green while asserting nothing. Record
locally, commit the file, and let CI run with this flag.

The two snapshot flags are opposites and pair up: `--snapshot-update` records
deliberately, `--no-snapshot-create` forbids recording by accident.

### List

> `bashunit test --list` · `bashunit test --dry-run`

Print the tests that *would* run, then exit without running any of them.
`--dry-run` is an alias, for anyone arriving from shellspec.

```bash
./bashunit --list tests/
# tests/unit/assert_test.sh::test_assert_equals
# tests/unit/assert_test.sh::test_assert_contains
# ...
# 412 tests
```

Test ids go to **stdout**, one `path::function` per line; the count goes to
**stderr**, so the list pipes cleanly into `grep`, `fzf` or a CI matrix.

Every selection mechanism applies exactly as it would in a real run —
`--filter`, `--tag`, `--exclude-tag`, `--shard`, `--rerun-failed`, `--changed`,
`--random-order --seed`, and `file::fn` / `file:LINE`. That makes it the way to
answer questions that previously needed a full run per answer:

```bash
# Are the shards balanced?
for i in 1 2 3 4; do
  printf '%s: ' "$i"; ./bashunit --list --shard "$i/4" tests/ | wc -l
done

# Which tests does this filter actually select?
./bashunit --list --filter "snapshot" tests/

# What order will seed 42 use?
./bashunit --list --random-order --seed 42 tests/
```

An empty selection prints nothing and exits **0** — this is a query, not a run,
so a filter matching nothing is an empty answer rather than the "No tests found"
error a real run reports.

Test files are still *sourced* (that is how their functions are discovered), but
no test body and no lifecycle hook runs, and no report file is written. What a
file prints to stdout while it is sourced goes to stderr.

A file that cannot be loaded, for example because of a syntax error, is reported
on stderr and the command exits with **1**. The list still holds the tests of the
other files.

A test using a `@data_provider` is listed **once**, by function. Pass its ID to `--id` to run all its rows.

#### JSON output

> `bashunit test --list --output json`

Use `--output json` with `--list` or `--dry-run` to print the discovery document. The existing `--list-format json` spelling produces the same result. When both options are given, their formats must agree.

```bash
./bashunit --list --list-format json tests/ | jq '.tests[] | select(.tags[]? == "slow")'
```

```json
{
  "count": 2,
  "tests": [
    { "id": "tests/unit/example_test.sh::test_slow_path",
      "file": "tests/unit/example_test.sh", "function": "test_slow_path",
      "name": "Slow path", "line": 12, "tags": ["slow"] }
  ]
}
```

An unsupported format is rejected rather than silently falling back to `text`.

#### List tags

> `bashunit test --list-tags`

Print the tags carried by the selected files, one per line, sorted and without
duplicates, then exit without running anything.

```bash
./bashunit --list-tags tests/
# api
# db
# slow
```

Tags exist only inside `# @tag` / `# @tags` comments, so a mistyped `--tag`
selects nothing and leaves you guessing the right name. This is the list to
check against — and, being nothing but the names on stdout (not even the
`N tests` count `--list` writes to stderr), it pipes:

```bash
./bashunit --list-tags tests/ | while read -r tag; do
  printf '%s: ' "$tag"; ./bashunit --list --tag "$tag" tests/ | wc -l
done
```

It implies `--list`: the answer comes from scanning the selected files, and
nothing may run to produce it. A selection carrying no tag prints nothing and
exits **0**, like any other query.

### Rerun failed

> `bashunit test --rerun-failed`

Replay the recorded failing tests after a red suite.

Every run records its failing tests as `<test_file>:<function_name>` lines in
`.bashunit/last-failed` under the working directory (one write at the end of a
run, so a plain `fail`, then `--rerun-failed` works without planning ahead).
A run replaces entries for the tests it executed and keeps the rest. A
successful full run using the default test directory or project root clears
the cache, including renamed or deleted tests. A green subset preserves
unexecuted failures.
With `--rerun-failed`, discovery is restricted to the recorded files and each
file is filtered to the recorded functions; if
the cache is missing or empty, bashunit prints a short notice and runs the full
suite.

With paths, only the failures in these paths are replayed. When none of the paths
has a recorded failure, bashunit says so and runs all their tests.

Add `.bashunit/` to your `.gitignore`:

```bash [.gitignore]
.bashunit/
```

Notes:

- Works with `--parallel` (same cache format).
- Composes with `--filter`/`--tag` — both filters apply (intersection).
- Data-provider tests record the base function name once; replaying runs all its
  data rows.
- Entries pointing at deleted files or functions are skipped, not fatal.

::: code-group
```bash [Rerun only what just failed]
bashunit test tests/                       # some tests fail
bashunit test --rerun-failed               # replay just those
bashunit test --rerun-failed tests/unit    # replay those in tests/unit
```
```bash [Env variable]
BASHUNIT_RERUN_FAILED=true bashunit test tests/
```
:::

### Repeat

> `bashunit test --repeat <n>`

Run each selected test n times. Where [`--retry`](#test-options) mitigates
flakiness after it has already burned a CI run, `--repeat` goes looking for it:

```bash
bashunit test tests/ --repeat 50 --filter flaky_candidate
```

The test is reported **once**, with the aggregate outcome, and the assertion
counts are those of the deciding iteration rather than the sum of all of them.
A failure names the iteration it happened on:

```
✗ Failed: My test
    Expected 'ready'
    but got  'pending'
    at tests/my_test.sh:12
    (failed on iteration 7 of 50)
```

Iterating stops at the first failing iteration: the test is already going to be
reported failed, and the remaining iterations cannot change that.

**Interaction with `--retry`.** Repeat is the outer loop, retry the inner one.
Each iteration gets its full retry budget before the next iteration starts, so
`--repeat 2 --retry 1` runs the body at most four times, and an iteration that
recovers on its retry lets the next iteration begin.

Notes:

- `--repeat 1` behaves exactly as if the flag were absent.
- `--repeat 0`, a negative value and a non-numeric value are usage errors, not
  silent no-ops.
- Per-test `set_up` / `tear_down` run once per iteration; `set_up_before_script`
  runs once for the file, as always.
- Works under `--parallel`: each worker repeats its own test.

::: code-group
```bash [Hammer one suspect test]
bashunit test --repeat 50 --filter flaky_candidate
```
```bash [Env variable]
BASHUNIT_REPEAT=10 bashunit test tests/
```
:::

### Flaky tests

> `bashunit test --retry 2 --fail-on-flaky`

A test that failed and then passed on a retry is **flaky**: it passed, so the
run stays green, but the summary says so.

```
Tests:      12 passed, 1 flaky, 12 total
```

The flaky count is a facet of `passed`, not a seventh outcome, which is why it
is not added to the total. Without it a retried failure is indistinguishable
from a clean run, and flakiness never gets triaged.

Every report counts it. Some also say why the **first attempt** failed, which the
retry would otherwise discard:

| Format | Output |
|--------|--------|
| JUnit | `<flakyFailure>` with the reason inside the `<testcase>`, rendered natively by Jenkins and GitLab. Not counted in `failures` |
| TAP | `ok N - name # TODO flaky (retried 1/2)` |
| JSON | `"status": "flaky"`, `"retries": N` and the reason as `message`, plus a `flaky` key in the summary |
| HTML | its own row styling |
| Markdown | a row in the table of results |
| GitHub Actions | a `::warning` annotation with the reason |

Add `--fail-on-flaky` to turn a flaky run red, mirroring
[`--fail-on-risky`](#test-options):

```bash
bashunit test tests/ --retry 2 --fail-on-flaky
```

Notes:

- `--retry 0` (the default) can never produce a flaky result: nothing is retried.
- Counters are correct under `--parallel`; the retry count crosses the fork in
  the per-test payload.
- Flaky never changes the exit code on its own.

::: code-group
```bash [Surface flakiness in CI]
bashunit test --retry 2 --report-junit report.xml
```
```bash [Env variable]
BASHUNIT_FAIL_ON_FLAKY=true bashunit test tests/ --retry 2
```
:::

### Order by

> `bashunit test --order-by <mode>`

Choose the execution order. Three modes:

| Mode | Order |
|------|-------|
| `defined` | Definition order. The default. |
| `defects` | Tests that failed on the last recorded run first, then everything else. |
| `random` | Shuffled, the same mode `--random-order` selects. |

`defects` reads the same `.bashunit/last-failed` cache
[`--rerun-failed`](#rerun-failed) writes, but it **reorders instead of
narrowing**: the whole suite still runs. Paired with `--stop-on-failure`, that
turns the pre-push check from minutes into seconds, because the tests most
likely to fail run first.

```bash
bashunit test tests/ --order-by defects --stop-on-failure
```

Notes:

- With no cache file the order falls back to `defined`, silently.
- `--order-by random` and `--random-order` are the same mode, and `--seed`
  applies to both.
- Combining it with `--rerun-failed` is allowed: `--rerun-failed` still narrows
  the selection, `--order-by` only orders what survives.
- Under `--parallel` the recorded failures are dispatched first.

::: code-group
```bash [Fail fast on known-bad tests]
bashunit test --order-by defects --stop-on-failure
```
```bash [Env variable]
BASHUNIT_ORDER_BY=defects bashunit test tests/
```
:::

### Changed

> `bashunit test --changed [<ref>]`

Run only the test files your branch touched. Where
[`--rerun-failed`](#rerun-failed) needs a previous red run, `--changed` needs
only git, so it works on the first run of a fresh branch.

```bash
bashunit test tests/ --changed          # against origin/HEAD, then HEAD
bashunit test tests/ --changed main     # against main
bashunit test tests/ --changed HEAD~3   # against three commits ago
```

The selection is every test file git reports as touched since `<ref>`, which
merges three sources: the commit range `<ref>...HEAD`, the staged and unstaged
edits on top of `HEAD`, and untracked new files. Deleted test files are dropped,
and a rename selects its new path only.

Notes:

- Composes with `--filter`/`--tag` — both apply (intersection).
- The ref argument is optional, so a value that is also an existing path is read
  as the run's path, not as a ref. Write `--changed ./main` or set
  `BASHUNIT_CHANGED_REF` when you mean the ref.
- Outside a git work tree, or with a ref that does not resolve, the run exits
  non-zero with a message rather than quietly running everything.
- No changed test file is not an error in itself: the run reports `No tests
  found` and exits `1`, the same as any other empty selection.
- Source changes are not mapped to the tests that cover them. Only test files
  are selected.

::: code-group
```bash [Fastest branch loop]
bashunit test --changed main
```
```bash [Env variables]
BASHUNIT_CHANGED=true BASHUNIT_CHANGED_REF=main bashunit test tests/
```
:::

### No Progress

> `bashunit test --no-progress`

Suppress real-time progress display during test execution, showing only the final summary.

When enabled, bashunit hides:
- Per-test output (pass/fail messages or dots)
- File headers ("Running tests/...")
- Hook completion messages
- Spinner during parallel execution

The final summary with test counts and results is still displayed.

This is useful for:
- CI/CD pipelines where streaming output causes issues
- Log-restricted environments
- Reducing output noise when only the final result matters

::: code-group
```bash [Example]
bashunit test tests/ --no-progress
```
```[Output]
bashunit | Tests: 10
Tests:      10 passed, 10 total
Assertions: 25 passed, 25 total

 All tests passed
Time taken: 1.23s
```
:::

### Strict Mode

> `bashunit test --strict`

Enable strict shell mode (`set -euo pipefail`) for test execution.

By default, tests run in permissive mode which allows:
- Unset variables without errors
- Non-zero return codes from commands
- Pipe failures to be ignored

With `--strict`, your tests run with bash strict mode enabled, catching
potential issues like uninitialized variables and unchecked command failures.
The error names the command that failed and its line.

To stop at a failing command only, and only in one file, see
[Stop a test at a failing command](/test-files#stop-a-test-at-a-failing-command).

::: code-group
```bash [Example]
bashunit test tests/ --strict
```
:::

### Skip Env File

> `bashunit test --skip-env-file`

Ignore the settings in `.env` and `.bashunitrc` and use the current shell environment only. [Named suites](/configuration#named-suites) still work.

By default, bashunit loads variables from `.env` which can override environment
variables set in your shell. Use `--skip-env-file` when you want to:
- Run in CI/CD where environment is pre-configured
- Override `.env` values with shell environment variables
- Avoid `.env` interfering with your current settings

::: warning Important
Only environment variables are inherited from the parent shell. Shell functions
and aliases are NOT available in tests due to bashunit's subshell architecture.
Use a [bootstrap file](/configuration#bootstrap) to define functions needed by your tests.
:::

::: code-group
```bash [Example]
BASHUNIT_SIMPLE_OUTPUT=true ./bashunit test tests/ --skip-env-file
```
:::

### Login Shell

> `bashunit test -l|--login`

Run tests in a login shell context by sourcing profile files.

When enabled, bashunit sources the following files (if they exist) before each test:
- `/etc/profile`
- `~/.bash_profile`
- `~/.bash_login`
- `~/.profile`

Use this when your tests depend on environment setup from login shell profiles, such as:
- PATH modifications
- Shell functions defined in `.bash_profile`
- Environment variables set during login

::: code-group
```bash [Example]
bashunit test tests/ --login
```
:::

### Coverage

> `bashunit test --coverage`

Enable code coverage tracking for your tests. See [Coverage](/coverage) for setup and report options.

::: code-group
```bash [Basic usage]
bashunit test tests/ --coverage
```
```bash [With options]
bashunit test tests/ --coverage --coverage-paths src/,lib/ --coverage-min 80
```
:::

**Coverage options:**

| Option                          | Description                                                                 |
|---------------------------------|-----------------------------------------------------------------------------|
| `--coverage`                    | Enable coverage tracking                                                    |
| `--coverage-paths <paths>`      | Comma-separated paths to track (default: auto-discover from test files)     |
| `--coverage-exclude <patterns>` | Comma-separated patterns to exclude (default: `tests/*,vendor/*,*_test.sh,*Test.sh`) |
| `--coverage-report [file]`      | LCOV output file path (default: `coverage/lcov.info`)                       |
| `--coverage-report-html [dir]`  | Generate HTML report (default: `coverage/html`)                             |
| `--coverage-report-cobertura [file]` | Cobertura XML for GitLab, Azure and Jenkins (default: `coverage/cobertura.xml`) |
| `--coverage-min <percent>`      | Minimum coverage percentage; fails if below                                 |
| `--coverage-diff <ref>`         | Report only the lines changed since `<ref>`                                 |
| `--no-coverage-report`          | Show console report only, don't generate LCOV file                          |

Both `--coverage-report` and `--coverage-report-html` take an optional value and fall back
to their default path when the next argument is another flag or absent. A value cannot be
told apart from a test path, so write the path before them: `bashunit tests/ --coverage-report`.


::: tip
Coverage works with parallel execution (`-p`). Each worker tracks coverage independently, and results are aggregated before reporting.
:::

### Cobertura XML

> `bashunit test --coverage --coverage-report-cobertura [file]`

LCOV feeds Codecov and Coveralls; Cobertura is the format the CI platforms with built-in coverage UIs consume: GitLab merge-request coverage visualisation, Azure DevOps `PublishCodeCoverageResults` and the Jenkins Coverage plugin. The report groups files into packages by directory, emits per-line hits with `condition-coverage` on branch lines, and keeps `filename` attributes repository-relative — GitLab silently shows nothing for absolute paths. It coexists with the LCOV and HTML reports in a single run.

```bash
bashunit test tests/ --coverage --coverage-report-cobertura
```

```yaml
# .gitlab-ci.yml
test:
  script: bashunit test tests/ --coverage --coverage-report-cobertura
  artifacts:
    reports:
      coverage_report:
        coverage_format: cobertura
        path: coverage/cobertura.xml
```

### Diff coverage

> `bashunit test --coverage --coverage-diff <base-ref>`

Restrict the console report to the lines changed since a base ref, so a pull request is
judged on the code it touched. See [Coverage > Diff coverage](/coverage#diff-coverage).

## assert

> `bashunit assert <function> [args...]`
>
> `bashunit assert "<command>" <assertion> <arg> [<assertion> <arg>...]`

Run assertions without creating a test file. The function name works with or without the
`assert_` prefix.

::: code-group
```bash [Single assertion]
bashunit assert equals "foo" "foo"
bashunit assert exit_code 0 "echo 'success'"
```
```bash [Several assertions on one command]
bashunit assert "./my_script.sh" exit_code "0" contains "success" not_contains "error"
```
:::

See [Standalone](/standalone) for the full story. `bashunit test --assert` is the
deprecated form of the first mode.

## bench

> `bashunit bench [path] [options]`

Run benchmark functions prefixed with `bench_`. Use `@revs` and `@its` comments to control revolutions and iterations.

::: code-group
```bash [Examples]
# Run all benchmarks
bashunit bench

# Run specific benchmark file
bashunit bench benchmarks/parser_bench.sh

# With filter
bashunit bench --filter "parse"
```
:::

### Bench Options

| Option | Description |
|--------|-------------|
| `-e, --env, --boot <file>` | Load custom env/bootstrap file (supports args) |
| `-f, --filter <name>` | Only run benchmarks matching name |
| `-s, --simple` | Simple output |
| `--detailed` | Detailed output (default) |
| `-vvv, --verbose` | Show execution details |
| `--skip-env-file` | Ignore the settings in `.env` and `.bashunitrc` |
| `-l, --login` | Run in login shell context |
| `--no-color` | Disable colored output (honors `NO_COLOR`) |
| `-h, --help` | Show the bench help |

## watch

> `bashunit watch [path...] [test-options]`

Dedicated watch subcommand that uses **OS file-event notifications** (no
polling) to re-run tests as soon as a `.sh` file changes. Any option accepted
by `bashunit test` is also accepted here, in any position: a path is every
argument that is not an option or an option's value. With `--id`, the selected test
file is watched by default. An explicit file is watched regardless of its
extension. An explicit directory watches its `.sh` files while rerunning the
selected ID.

A path can name tests, as in `tests/login_test.sh::test_login` or
`tests/login_test.sh:12`. If there is a `src/` directory at the start, it is watched
as well, like with [`--watch`](#watch-mode).

Failed tests keep the watch loop running so the next edit can rerun them. So does a
watched file that is gone for a while, for example when git changes the branch: the
tests run again when it is back. Invalid test options end the command with an error.

When neither `inotifywait` nor `fswatch` is installed, it no longer fails:
it falls back to a **pure-shell polling loop** and prints a short notice.
Polling checks every `BASHUNIT_WATCH_INTERVAL` seconds (default `2`) using
`find -newer`, so it detects created and modified `.sh` files; deleted files
are not detected on the fallback path. Install one of the tools above for
instant, event-driven triggers.

::: code-group
```bash [Examples]
# Watch current directory
bashunit watch

# Watch the tests/ directory, and src/ if there is one
bashunit watch tests/

# Rerun one test when its file or src/ changes
bashunit watch tests/login_test.sh::test_login

# Watch and filter by name
bashunit watch tests/ --filter user

# Watch with simple output
bashunit watch tests/ --simple

# Rerun one exact test when its file changes
bashunit watch --id 'tests/login_test.sh::test_login'

# Watch source files while rerunning one exact test
bashunit watch src/ --id 'tests/login_test.sh::test_login'
```
:::

::: tip Recommended for instant triggers
- **Linux:** `inotifywait` (`sudo apt install inotify-tools`)
- **macOS:** `fswatch` (`brew install fswatch`)

Without either tool, bashunit degrades to polling (see above) instead of
failing. The portable [`-w/--watch`](#watch-mode) flag on `bashunit test` also polls, but
on a fixed 1-second loop: `BASHUNIT_WATCH_INTERVAL` applies to this subcommand's fallback
only.
:::

## doc

> `bashunit doc [options] [filter]`

Display documentation for assertion functions.

| Option | Description |
|--------|-------------|
| `--custom` | Show only the assertions your project defines |
| `-e, --env, --boot <file>` | Load a bootstrap file defining custom assertions |

With a bootstrap loaded, `bashunit doc` appends a **Custom assertions** section
rendering the comment block above each of your own `assert_*` functions. See
[Custom asserts](/custom-asserts).

::: code-group
```bash [Examples]
# Show all assertions
bashunit doc

# Filter by name
bashunit doc equals

# Show file-related assertions
bashunit doc file

# Show only your project's assertions
bashunit doc --custom --boot tests/bootstrap.sh
```
```[Output]
## assert_equals
--------------
> `assert_equals "expected" "actual"`

Reports an error if the two variables are not equal...

## assert_not_equals
--------------
...
```
:::

## init

> `bashunit init [directory]`

Initialize a new test directory with sample files. A directory containing whitespace gets a separate, quoted workflow command so CI can run it without a committed `.env` file.

::: code-group
```bash [Examples]
# Create tests/ directory (default)
bashunit init

# Create custom directory
bashunit init spec
```
```[Output]
> Created tests/bootstrap.sh
> Created tests/example_test.sh
> Created .github/workflows/tests.yml
> Created .env
> bashunit initialized in tests
> Run the tests: lib/bashunit
```
:::

Creates:
- `tests/bootstrap.sh` - Setup file for test configuration
- `tests/example_test.sh` - Sample test file to get started
- `.github/workflows/tests.yml` - CI workflow using the official action
- `.env` with `BASHUNIT_BOOTSTRAP="tests/bootstrap.sh"`, plus `BASHUNIT_DEFAULT_PATH="<dir>"` for a custom directory so a bare `bashunit` runs it

An existing `BASHUNIT_BOOTSTRAP=` or `BASHUNIT_DEFAULT_PATH=` line in `.env` is commented out first, so the new value
takes effect.

## upgrade

> `bashunit upgrade`

Upgrade bashunit to the latest version.

::: code-group
```bash [Example]
bashunit upgrade
```
```[Output]
> Upgrading bashunit to latest version
> Checksum verified (<sha256>)
> bashunit upgraded successfully to latest version <x.y.z>
> What changed: https://github.com/TypedDevs/bashunit/releases/tag/<x.y.z>
```
:::

The download is checked against the release `checksum` asset before it replaces the installed binary, with the same `BASHUNIT_VERIFY_CHECKSUM` rules as [`install.sh`](/installation#install-sh): a mismatch always stops the upgrade, `true` also stops it when the checksum cannot be checked, and `false` skips the check.

## Global Options

These options work without a subcommand:

### Version

> `bashunit --version`

Display the current version.

::: code-group
```bash [Example]
bashunit --version
```
```-vue [Output]
bashunit - {{ pkg.version }}
```
:::

### Help

> `bashunit --help`

Display help message with available commands.

::: code-group
```bash [Example]
bashunit --help
```
```[Output]
Usage: bashunit <command> [arguments] [options]

Commands:
  test [path]         Run tests (default command)
  bench [path]        Run benchmarks
  assert <fn> <args>  Run standalone assertion
  doc [filter]        Display assertion documentation
  init [dir]          Initialize a new test directory
  watch [path]        Watch files and re-run tests on change
  upgrade             Upgrade bashunit to latest version

Global Options:
  -h, --help          Show this help message
  -v, --version       Display the current version

Run 'bashunit <command> --help' for command-specific options.
```
:::

Each subcommand also supports `--help`:

```bash
bashunit test --help
bashunit bench --help
bashunit watch --help
bashunit doc --help
```

## Invalid input

bashunit validates its options before running anything and exits non-zero on a bad one.
It never silently ignores an option it does not understand — a typo would otherwise
produce a passing run that did something other than what you asked.

### Unknown options

An argument that looks like an option but matches nothing is an error, not a test path:

```bash
bashunit --parralel tests/
```
```[Output]
Error: unknown option '--parralel', did you mean '--parallel'? Run 'bashunit test --help' to list the available options.
```

Without this, `--parralel` ran the suite **sequentially** and still exited `0`, and
`--filterr foo` swallowed both the flag and its value and ran the whole suite.

### Invalid values

`--jobs`, `--retry`, `--test-timeout`, `--coverage-min` and `--seed` require a
non-negative integer; `--repeat` requires an integer of at least `1`. The largest number
is `999999999`, and `9223372036854775807` for `--seed`. Leading zeros do not matter, so
`08` is `8`. `--jobs` also accepts `auto`. `--output` accepts
only `text`, `tap`, `json` and `junit`; `--shard` requires `<index>/<total>`;
and `--gha-annotations`, `--order-by` and
`--list-format` accept only their listed modes:

```bash
bashunit --jobs abc tests/
```
```[Output]
Error: BASHUNIT_PARALLEL_JOBS (--jobs) must be a non-negative integer or auto, got 'abc'.
```

The settings that are on or off accept only `true` and `false`, see
[configuration](/configuration#true-or-false).

The same check applies to the equivalent `BASHUNIT_*` environment variables, including
the env-only `BASHUNIT_COVERAGE_THRESHOLD_LOW`, `BASHUNIT_COVERAGE_THRESHOLD_HIGH` and
`BASHUNIT_PROFILE_COUNT`.

### Unusable paths

The bootstrap file must be readable, and every report destination must be writable.
Both are checked **before** the suite runs, so a bad path fails immediately rather than
after a green run has already reported success:

```bash
bashunit --env missing.sh tests/
bashunit --report-json /nope/dir/out.json tests/
```
```[Output]
Error: the bootstrap file does not exist: 'missing.sh'.
Error: BASHUNIT_REPORT_JSON cannot be written: '/nope/dir/out.json'.
```

When a report cannot be written at the end, for example because a test deleted its folder,
the run says so and exits with `1`. The same goes for a report of a parallel run that does not
have all tests, because a test deleted the temporary files of the run.

::: tip
A `0` exit code means nothing *failed* — a run that was entirely skipped, incomplete or
risky also exits `0`. Add [`--fail-on-risky`](#test-options) or read the counts from
[`--report-json`](#reports).
:::

## Related

- [Configuration](/configuration) — set the same options via env vars and config files
- [Test files](/test-files) — how bashunit discovers and names test files
- [Coverage](/coverage) — code coverage tracking
- [Benchmarks](/benchmarks) — performance benchmarks with `bashunit bench`

<script setup>
import pkg from '../package.json'
</script>
- [Standalone](/standalone) — run assertions without a test file
