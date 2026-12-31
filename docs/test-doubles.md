---
description: "Create test doubles in bashunit: use mocks to override functions and spies to assert calls and arguments, with parallel-safe isolation per test."
---

# Test doubles

Test doubles let you override an existing function to write tests isolated from external behaviour: use mocks to replace a function's output, and spies to assert that a function was called, with which arguments, and how many times.

Spies record calls in temporary files scoped to each test run, preventing clashes when tests run in parallel with `BASHUNIT_PARALLEL_RUN`.

## bashunit::mock
> `bashunit::mock "function" "body"`

Replace a callable's behavior.

::: code-group
```bash [Example]
function test_example() {
  bashunit::mock ps echo hello world

  assert_same "hello world" "$(ps)"
}
```
:::

> `bashunit::mock "function" <<< "output"`

Replace a callable's output with a here-string for a single line:

```bash
bashunit::mock uname <<< "Linux"
```

The text is returned as written: quotes, `$`, backticks and `$(...)` are printed, not run. Trailing blank lines are dropped. To build the output when the mock is called, from its arguments or variables, use the `bashunit::mock <command> <implementation>` form above.

For multi-line output rely on a here-document:

```bash
bashunit::mock ps <<EOF
PID TTY          TIME CMD
13525 pts/7    00:00:01 bash
24162 pts/7    00:00:00 ps
EOF
```

::: code-group
```bash [Example]
function test_example() {
  function code() {
    ps a | grep bash
  }

  bashunit::mock ps<<EOF
PID TTY          TIME CMD
13525 pts/7    00:00:01 bash
24162 pts/7    00:00:00 ps
EOF

  assert_same "13525 pts/7    00:00:01 bash" "$(code)"
}
```

:::
A single all-digits argument sets the exit code, as with `bashunit::spy`. The mock produces no output:

::: code-group
```bash [Example]
function test_example() {
  bashunit::mock curl 1

  local code=0
  curl https://example.com || code=$?

  assert_same "1" "$code"
}
```
:::

To produce output *and* a non-zero exit code, pass a function: `bashunit::mock curl my_failing_curl`.

Mocked functions are also available inside subshells:

::: code-group
```bash [Example]
function test_example() {
  bashunit::mock date echo "2024-05-01"

  function run() {
    date
  }

  assert_same "2024-05-01" "$(run)"
}
```
:::

All arguments passed to the original call are forwarded to the mocked function, so you can mock different behavior depending on the arguments.

::: code-group
```bash [Example]
mockTool() {
  if [[ "$1" == "--version" ]]; then
    echo "1.2.3"
    return 0
  else
    echo "tool: '$1' is not a valid command."
    return 1
  fi
}

test_example() {
  local output
  bashunit::mock tool mockTool

  output="$(tool --version)"
  assert_successful_code
  assert_same "1.2.3" "${output}"

  output="$(tool foo)"
  assert_general_error
  assert_contains "is not a valid command" "${output}"
}

```
:::

### Mocking `read`

Mock `read` to fake user input. The double answers your code only: bashunit keeps reading with the real `read`, also inside a helper of yours whose name starts with `bashunit::`.

```bash
function ask_name() { read -r name; echo "Hello $name"; }
function answer_ada() { eval "$2=Ada"; }

function test_greets_the_user() {
  bashunit::mock read answer_ada

  assert_same "Hello Ada" "$(ask_name)"
}
```

## bashunit::mock_sequence
> `bashunit::mock_sequence "command" <answer> [<answer>…]`

A `bashunit::mock` gives the same answer forever, which cannot express the code
that most needs a double: retry loops, polling and backoff. A sequence answers
each call with the next entry.

Entries follow the same rule as `bashunit::mock`: an all-digits entry is an
**exit code**, anything else is a **body**, and the two can be mixed.

::: code-group
```bash [Example]
function test_retries_until_the_service_answers() {
  bashunit::mock_sequence curl 1 1 0

  assert_successful_code "$(fetch_with_retries 5)"
}

function test_mixes_codes_and_bodies() {
  bashunit::mock_sequence status 1 "echo ready"

  assert_general_error "$(status)"
  assert_same "ready" "$(status)"
}
```
:::

The **last entry repeats** once the sequence is exhausted, so a loop that runs
one iteration more than the test planned keeps the final answer instead of
falling off a cliff:

```bash
bashunit::mock_sequence flaky 1 0
flaky   # 1
flaky   # 0
flaky   # 0, and so on
```

Sequences live in the same registry as every other double, so they are undone
after the test and never leak into the next one — including under `--parallel`.
Declaring a sequence over a [spy](#bashunit-spy) keeps the recording, so the
calls can still be asserted:

```bash
bashunit::spy curl
bashunit::mock_sequence curl 1 0

assert_have_been_called_times 2 curl
```

## bashunit::unmock
> `bashunit::unmock "function"`

Removes a double, restoring the command or shell function it replaced and deleting the spy's state files. It is a no-op for a name that was never mocked or spied.

::: code-group
```bash [Example]
function test_example() {
  bashunit::mock ls echo "mocked"
  assert_same "mocked" "$(ls)"

  bashunit::unmock ls

  assert_not_same "mocked" "$(ls)"
}
```
:::

### Lifecycle of a double

You rarely need to call it, because doubles are cleaned up for you:

- A double created **inside a test** is removed after that test. There is no need to unmock in `tear_down`, and nothing leaks into the next test.
- A double created in **`set_up_before_script`** stays in place for every test in the file, and ends with the file.
- A double created in a [bootstrap file](/configuration#bootstrap) is there in every file. When a test file replaces or removes it, that ends with the file, too.

Each test runs in its own subshell, so `bashunit::unmock` only affects the test that calls it. Calling it on a `set_up_before_script` double suspends that double for the current test; the following tests still see it.

Reach for it when a single test needs the real command back after exercising the mocked path, or when it needs a spy's recorded calls to start over mid-test. Re-declaring a double does not require it: a second `bashunit::mock` or `bashunit::spy` on the same command replaces the first.

## Sandbox mode

> `bashunit test --sandbox`
> `bashunit test --sandbox-allow <cmd,...>`

A double only protects the command you remembered to double. A typo in the
mock name, or a `bashunit::unmock` earlier in the file, and the test reaches
the real `curl` — and passes, slowly and differently in CI.

Under `--sandbox` a test may only run commands it **mocked** or the run
**allowed**. Anything else fails the test with a message naming it:

::: code-group
```bash [Example]
function test_fetches_the_user() {
  curl "https://api.example.com/user/1"   # not mocked
}
```
```[Output]
✗ Error: Fetches the user
    Sandbox: 'curl' is not mocked and not allowed. Mock it with
    bashunit::mock, or run with --sandbox-allow curl.
```
:::

Mock it and the same test passes, because a mock is a shell function and
functions win over anything on `PATH`:

```bash
bashunit::mock curl echo '{"id":1}'
```

Notes:

- **Shell builtins are unaffected** (`echo`, `printf`, `[`, `test`, `read`),
  and so is everything bashunit itself needs while a test runs — the baseline
  allowlist covers `awk`, `sed`, `grep`, `cat`, `date`, `mktemp`, `git` and
  friends. The point is to constrain the test's reach to *services*, not to
  take coreutils away from it.
- Assertions work without an entry in the list. `assert_json_equals` starts the
  real `jq`, also when the test itself may not call it.
- `--sandbox-allow curl,jq` widens the allowlist; the flag is repeatable.
- `bashunit::unmock curl` inside a sandboxed test puts the block back, rather
  than handing the test the real command.
- A command invoked by **absolute path** (`/usr/bin/curl`) is not blocked, and
  neither is one that appears in `PATH` after the run started. On Windows a
  command reached from a **child process** (`bash -c 'curl …'`) is not blocked
  either, because narrowing `PATH` is not workable under Git Bash. See
  [ADR-012](https://github.com/TypedDevs/bashunit/blob/main/adrs/adr-012-sandbox-mode.md)
  for the mechanism and what it cannot see.
- Off by default. Enable it per run, or with `BASHUNIT_SANDBOX=true` in
  `.bashunitrc`.

## bashunit::spy
> `bashunit::spy "function"`

Overrides the original behavior of a callable to allow you to make various assertions about its calls.

::: code-group
```bash [Example]
function test_example() {
  bashunit::spy ps

  ps foo bar

  assert_have_been_called_with ps "foo bar"
  assert_have_been_called ps
}
```
:::

::: tip Failures list the recorded calls
When a call assertion fails, the recorded calls are printed below the failure, so you can tell "called with other arguments" from "called in another order" or "called more often than expected" without re-running:

```
✗ Failed: My test
    Expected 'first'
    but got  'second'
    Recorded calls to 'touch' (2):
      1: first
      2: second
```

Long logs stop after 10 entries and end with `… and N more`. Calls with more than 500 characters are cut.
:::

::: tip Call assertions require a registered spy
Every `assert_have_been_called*` / `assert_not_called` assertion fails when the name it targets was never passed to `bashunit::spy` — or was removed by `bashunit::unmock`, or belongs to a previous test:

```
✗ Failed: My test
    Expected 'tuoch'
    to be a spy; create it first with 'bashunit::spy tuoch'
```

Without that check a typo would report zero calls, so `assert_not_called tuoch` would pass while asserting nothing. Spies are cleared between tests, so spy inside the test that asserts on them. They also fail when the test deleted the temporary file with the calls.
:::

## assert_have_been_called
> `assert_have_been_called "spy"`

Reports an error if `spy` is not called.

::: code-group
```bash [Example]
function test_success() {
  bashunit::spy ps

  ps

  assert_have_been_called ps
}

function test_failure() {
  bashunit::spy ps

  assert_have_been_called ps
}
```
:::

## assert_have_been_called_with
> `assert_have_been_called_with spy expected [call_index]`

Reports an error if `spy` is not called with `expected`. When `call_index` is provided, the assertion checks the arguments of that specific call (starting at 1). Without `call_index` it checks the last invocation. Arguments are joined with spaces before comparison.

A never-called spy fails; `call_index` starts at 1 and must refer to a recorded call.

Only one call is compared, and the failure says which one (`compared 'the last of 2 calls'`). To match any recorded call, use [assert_have_been_called_with_any](#assert-have-been-called-with-any).

::: code-group
```bash [Example]
function test_success() {
  bashunit::spy ps

  ps foo
  ps bar

  assert_have_been_called_with ps "foo" 1
  assert_have_been_called_with ps "bar" 2
}

function test_failure() {
  bashunit::spy ps

  ps bar

  assert_have_been_called_with ps "foo" 1
}
```
:::


## assert_have_been_called_with_any
> `assert_have_been_called_with_any spy expected`

Reports an error if **no** recorded call of `spy` received `expected`. Use it when the requirement is "this side effect happened" rather than "this side effect happened last": `assert_have_been_called_with` only compares one call, so it breaks as soon as an unrelated call is added after it.

Arguments are joined with spaces, like `assert_have_been_called_with`.

::: code-group
```bash [Example]
function test_success() {
  bashunit::spy ps

  ps first
  ps second

  assert_have_been_called_with_any ps "first"
}

function test_failure() {
  bashunit::spy ps

  ps first
  ps second

  assert_have_been_called_with_any ps "third"
}
```
:::

## assert_have_been_called_with_args
> `assert_have_been_called_with_args spy expected...`

Reports an error if the last invocation of `spy` did not receive exactly these arguments. Arguments are compared one by one instead of being joined with spaces, so an argument containing a space cannot be confused with two arguments — the check `assert_have_been_called_with` cannot make.

There is no `call_index` parameter: a trailing number could not be told apart from a numeric argument.

::: code-group
```bash [Example]
function test_success() {
  bashunit::spy touch

  touch "a b"

  assert_have_been_called_with_args touch "a b"
}

function test_failure() {
  bashunit::spy touch

  touch "a b"

  # passes with assert_have_been_called_with, fails here
  assert_have_been_called_with_args touch "a" "b"
}
```
:::

## assert_have_been_called_nth_with
> `assert_have_been_called_nth_with "nth" "spy" "expected"`

Reports an error if the `nth` invocation of `spy` was not called with `expected`. The index starts at 1. Reports an error if `spy` was called fewer than `nth` times.

::: code-group
```bash [Example]
function test_success() {
  bashunit::spy ps

  ps first
  ps second
  ps third

  assert_have_been_called_nth_with 1 ps "first"
  assert_have_been_called_nth_with 2 ps "second"
  assert_have_been_called_nth_with 3 ps "third"
}

function test_failure() {
  bashunit::spy ps

  ps first

  assert_have_been_called_nth_with 1 ps "wrong"
}
```
:::

## assert_have_been_called_times
> `assert_have_been_called_times "expected" "spy"`

Reports an error if `spy` is not called exactly `expected` times.

::: code-group
```bash [Example]
function test_success() {
  bashunit::spy ps

  ps
  ps

  assert_have_been_called_times 2 ps
}

function test_failure() {
  bashunit::spy ps

  ps
  ps

  assert_have_been_called_times 1 ps
}
```
:::

## assert_have_never_been_called
> `assert_have_never_been_called "command"`

Asserts a spied command was **never** called. Same check as
`assert_have_been_called_times 0`, written the way the case that matters reads:
a destructive command that must not run.

::: code-group
```bash [Example]
function test_a_dry_run_deletes_nothing() {
  bashunit::spy rm

  deploy --dry-run

  assert_have_never_been_called rm
}
```
```[Output]
✗ Failed: A dry run deletes nothing
    Expected 'rm'
    to never have been called, but it was called once
    Recorded calls to 'rm' (1):
      1: -rf /tmp/build
```
:::

Failing prints the recorded calls, so the report says *what* ran rather than
only that something did. As with every assertion in this family, a command that
was never spied fails the assertion instead of passing vacuously.

## assert_not_called
> `assert_not_called "spy"`

Reports an error if `spy` has been executed at least once.

::: code-group
```bash [Example]
function test_success() {
  bashunit::spy ps

  assert_not_called ps
}

function test_failure() {
  bashunit::spy ps

  ps

  assert_not_called ps
}
```
:::

## Related

- [Assertions](/assertions) — the built-in assertion reference
- [Custom asserts](/custom-asserts) — build your own domain-specific assertions
- [Common patterns](/common-patterns) — real-world testing patterns
