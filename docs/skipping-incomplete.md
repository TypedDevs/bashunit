---
description: "Mark Bash tests as skipped or incomplete, add reasons, and skip tests based on commands, conditions, or operating systems."
---

# Skipping and incomplete tests

Use `bashunit::skip` for tests that cannot run in the current environment and `bashunit::todo` for tests awaiting implementation.

## bashunit::skip
> `bashunit::skip "[reason]"`

Marks a test as skipped and reports the optional reason. Skipped tests appear in the summary and do not cause a non-zero exit status.

::: code-group
```bash [Example]
function test_skipped() {
  if [[ $OS != "GEOS" ]]; then
    bashunit::skip && return
  fi

  assert_empty "not reached"
}

function test_skipped_with_reason() {
  if [[ $OS != "GEOS" ]]; then
    bashunit::skip "Not running under Commodore" && return
  fi

  assert_empty "not reached"
}
```
```[Output]
↷ Skipped: Skipped
↷ Skipped: Skipped with reason
    Not running under Commodore

Tests:      2 skipped, 2 total
Assertions: 2 skipped, 2 total
Some tests skipped
```
:::

## Conditional skips

`bashunit::skip` marks the test skipped but does **not** stop it, which is why
every example above ends in `&& return`. The four helpers below do both: they
mark the test skipped and end it right there.

> `bashunit::skip_if <condition> "[reason]"`
> `bashunit::skip_unless <condition> "[reason]"`
> `bashunit::skip_unless_command <command> [<command>…]`
> `bashunit::skip_on <windows|macos|linux> "[reason]"`

The condition of `skip_if`/`skip_unless` is evaluated as a shell command, so it
may carry arguments. `skip_unless_command` takes any number of commands and
reports `requires <command>` for the first one missing. `skip_on` accepts
`windows`, `macos` or `linux`; any other name is a usage error rather than a
test that silently never skips.

::: code-group
```bash [Example]
function test_file_permissions() {
  bashunit::skip_on windows "Git Bash fakes POSIX permissions"

  assert_file_permissions 644 "$file"
}

function test_decimal_math() {
  bashunit::skip_unless_command bc

  assert_equals "4.0" "$(calculate "1.5 + 2.5")"
}

function test_only_locally() {
  bashunit::skip_if "[ -n \"${CI:-}\" ]" "too slow for CI"

  assert_successful_code "$(long_running_job)"
}
```
```[Output]
↷ Skipped: File permissions
    Git Bash fakes POSIX permissions
↷ Skipped: Decimal math
    requires bc

Tests:      2 skipped, 1 passed, 3 total
```
:::

::: tip
Called from inside a test's own `$(...)` subshell, these helpers end that
subshell only — the same as any `exit`. Call them from the test body.
:::

::: warning Do not add `&& return` here
`bashunit::skip` only marks the test — execution continues, which is why it is
written `bashunit::skip "reason" && return`. The conditional skips stop the test
themselves, so they need no `return`, and adding one breaks them:

```bash
bashunit::skip_if "[ 1 -eq 2 ]" "not met" && return   # ✗ ends the test even though
                                                      #   the condition did not hold
assert_same 1 1                                       #   never runs
```

When the condition does not hold, `skip_if` returns `0`, so `&& return` fires and
the test finishes having asserted nothing. It is reported as **risky** rather
than passing, which is the only hint you get.
:::

## Skip from a hook

A skip in [`set_up`](/test-files#set-up-function) skips the test that is about to run. A skip in [`set_up_before_script`](/test-files#set-up-before-script-function) skips every test of the file. The conditional skips end the hook, too. A skip in a [data provider](/data-providers) skips the test that uses it.

::: code-group
```bash [Example]
function set_up_before_script() {
  bashunit::skip_unless_command docker

  docker pull --quiet alpine
}

function test_starts_in_a_container() {
  assert_same "hello" "$(docker run --rm alpine echo hello)"
}

function test_container_has_no_bash() {
  assert_unsuccessful_code "$(docker run --rm alpine bash)"
}
```
```[Output]
↷ Skipped: Starts in a container    requires docker
↷ Skipped: Container has no bash    requires docker

Tests:      2 skipped, 2 total
```
:::

The matching `tear_down` or `tear_down_after_script` still runs, so it must not need what is missing.

A skip cannot end the hook from a subshell, or from a function that the hook calls in an `if` or before `||`. The tests are skipped then too, but the rest of the hook runs first.

## bashunit::todo
> `bashunit::todo "[pending]"`

Marks a test as incomplete and reports the optional `[pending]` details. Incomplete tests appear in the summary and do not cause a non-zero exit status.

::: code-group
```bash [Example]
function test_incomplete() {
  bashunit::todo
}

function test_incomplete_with_pending_details() {
  bashunit::todo "Detailed description of what needs to be done"
}
```
```[Output]
✒ Incomplete: Incomplete
✒ Incomplete: Incomplete with pending details
    Detailed description of what needs to be done

Tests:      2 incomplete, 2 total
Assertions: 2 incomplete, 2 total
Some tests incomplete
```
:::

## Related

- [Assertions](/assertions) — the built-in assertion reference
- [Test files](/test-files) — test discovery and lifecycle hooks
- [Command line](/command-line) — CLI flags and options
