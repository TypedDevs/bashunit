# Changelog

Older releases are in the [changelog archive](docs/CHANGELOG-archive.md).

## Unreleased

### Breaking changes

A suite that passed with 0.53.0 can fail after this upgrade. bashunit now reports failures that it used to hide, and a few features behave differently.

#### Failures that are no longer hidden

These problems were already there, but the run could end with exit code 0.

- A failed assertion in a subshell fails the test, for example in the loop of `list_files | while read -r file; do assert_file_exists "$file"; done` or in `( ... )`. The test passed when it had another assertion, and was risky otherwise. Passed assertions in there are counted as well (#1578)
- `assert_is_file_empty` and `assert_file_not_contains` fail when the file does not exist or cannot be read, and `assert_duration` and its variants when the command does not exist or has a syntax error. A typo in the path or the command made them pass (#1579)
- `assert_file_contains` and `assert_matches` look for all lines of a text or a pattern with several lines, and `assert_string_matches_format` compares all lines of the value. One of them was enough to pass (#1579)
- `assert_json_equals` fails when both sides are empty, for example because the commands that should print them failed (#1579)
- On macOS, `assert_file_not_contains` and `assert_not_matches` also look at lines with a byte that is not valid UTF-8, such as an accent saved as Latin-1. They passed when the text was in such a line, and `assert_file_contains` and `assert_matches` did not find it (#1579)
- A test fails when the shell reports `Permission denied`, `No such file or directory`, `Is a directory`, `Not a directory`, `Bad file descriptor`, `Argument list too long`, `unary operator expected`, ``missing `]'`` or `integer expected` (Bash 5.3), or cannot run a script because its interpreter is missing. This includes `set_up`, `tear_down` and the scripts that a test calls. To test such an error on purpose, [capture or silence it](https://bashunit.com/test-files#shell-errors-in-a-test) (#1559, #1565)
- The common shell errors count in every language. In languages other than English, only an error in the last command of a test did (#1559)
- A failed assertion in `set_up_before_script`, in `tear_down_after_script` or outside any function fails the run (#1551)
- A command that fails with a shell error while a test file or a benchmark loads fails the run with `Cannot load the file`, for example when the file sources a script that does not exist. The message was lost, and the tests ran without that script. An error that the file handles, as in `source ./optional.sh || true`, does not count (#1575)
- A shell error in a data provider, such as a missing command, fails the test. It ran with the rows that were left (#1575)
- A failed assertion in a data provider fails the test. Its message became rows of data, so a test that accepts any text passed (#1592)
- A failed assertion also fails the test when the test sets its own `EXIT` trap, when it calls `exec` afterwards, or when `tear_down` calls `exit`. Sequential runs reported such a test as risky (#1553)
- Doubles of shell commands no longer hide failures. A double of `:`, `exit` or `wait` in `set_up_before_script` did, and one of `printf` made `assert_string_not_matches_format` and a few other assertions pass (#1560)
- `--list`, `--dry-run` and `--list-tags` report a test file that cannot be loaded on stderr and exit with 1. The error was printed into the list, which also broke the output of `--list-format json` (#1554)
- On macOS, a byte that is not valid UTF-8, such as an accented name saved as Latin-1, no longer hides the rest of a file. Data providers, duplicate test names, tags, `@skip`, other annotations and benchmark settings after it were ignored, and `--coverage-diff` reported 0/0 (100%). On Linux too, `file:line` could run the wrong test (#1547)
- On Bash 5.0 to 5.2, such a byte at the end of a line or a value no longer hides what stands behind it. A data provider lost values and rows, an annotation behind a skip reason or a tag was ignored, and `assert_line_count` and the assertions about the calls of a spy counted wrong, so a wrong number could pass (#1577)
- The wrong use of an assertion, such as `assert_same` with one argument, also fails a test that printed text without a newline before it, as with `printf` (#1567)
- The wrong use of an assertion outside of any function fails the run (#1567)
- `# @data_provider`, `# @tag`, `# @skip`, `# @timeout` and `# @retry` work for every test name. They were ignored when it has an accent, a dash or a dot, such as `test_año`, or when the file has a `=` in its name, such as `x=1_test.sh` (#1567)
- Two tests with the same name in a file are also reported when the name has such a character or `::1::`. The second one replaced the first (#1567)
- Several paths with a test name or a line, such as `a_test.sh::test_one b_test.sh:12`, each select from their own file. Only the last one counted, and for every file, so other tests ran than the ones you asked for. A name that matches no test now fails the run (#1568)
- On Bash 3.0, `--strict` fails a test when a command in one of its hooks fails, and `--coverage-diff` rejects a git ref that does not exist (#1549)
- On Bash 3.0, tests with `::1::` in their name run. They were left out without a message (#1567)
- With `--output tap`, a test that fails after `bashunit::skip` is `not ok`. It was `ok` with `# SKIP`, so a TAP reader took it for a skipped test (#1581)
- `--output tap` ends with exit code 1 when no test ran, and with `--fail-on-flaky` when a test was flaky, like the other formats. It ended with 0 (#1581)
- On Bash 3.2, which macOS has, and on Bash 4.0 to 4.3, a hook fails at a command substitution that fails, for example `TOKEN=$(get_token)`. It went on without the value and passed (#1587)
- On Bash 3.2, which macOS has, and on every version before 4.2, `${name:?}` without a value fails a test with `--strict`. The test ended there and passed (#1588)
- `assert_not_contains`, `assert_string_not_starts_with` and `assert_string_not_ends_with` see a newline at the end of the value when the text to exclude ends with one, for example `assert_not_contains $'\n' $'text\n'`. They passed, and `assert_contains` did not find such a text (#1587)

#### Failures that parallel runs hid

- A test fails when the shell reports an error, such as a missing command, when it misuses a bashunit function, such as `assert_same` with one argument, or when it is killed. It counted as passed, or as risky when it was killed. Sequential runs already failed, except for a killed test with `--test-timeout` (#1552)
- A run no longer ends with `All tests passed` while tests are missing from the totals. They went missing when the system killed a worker process, for example because memory ran out, when `set_up_before_script` changed the folder with a relative `TMPDIR` (#1563), when a file hook used `set -e` with `--strict`, or when another file used `set -E` with an `ERR` trap that exits (#1551)
- With `--sandbox`, a blocked command fails the test that called it. It could fail another test instead, or none (#1552)

#### What you may need to change

- `exit` at the top level of a test file, in `set_up_before_script` or in `tear_down_after_script` stops the run with an error that names the file, even `exit 0` or an `exit` in a sourced script. The run ended without a word, often with exit code 0, and the remaining tests did not run. To skip a test file, use `return` at its top level, or [skip each test](https://bashunit.com/test-files#scripts-that-call-exit) when no other file runs, because a run without tests fails. In a parallel run, an `exit` in `tear_down_after_script` fails the hook and the run goes on (#1551)
- `bashunit::mock` with a here-string or here-document returns the text as written, including `$`, backticks and quotes. Remove any extra `\"`, `\$` or `\\` that worked around this. To use `$1` or variables at call time, write `bashunit::mock <command> <implementation>` (#1470)
- `bashunit::mock`, `bashunit::mock_sequence` and `bashunit::spy` refuse `[`, `break`, `builtin`, `continue`, `local`, `return` and `shift`, because bashunit or the double itself needs them. Remove such doubles. One of `return` or `builtin` started processes without end (#1560)
- `assert_matches` and `assert_not_matches` treat an empty value as one empty line, so `^$` and `.*` match it. For example, `assert_not_matches '^$' ""` fails now (#1474)
- `--skip-env-file` and `--no-color` work in the released `bashunit` file, where they did nothing. A run with `--skip-env-file` no longer gets settings from `.env` or `.bashunitrc`, so set them in the environment or pass flags (#1549)
- Only functions that start with lowercase `test_` run, even in a file that sets `shopt -s nocasematch`. There, `Test_login` ran too. Rename such a function, which the list at the end of the run names (#1546, #1569)
- A test file that several paths name runs once, for example with `tests tests/a_test.sh`. It ran once per path, so the totals can be lower (#1568)
- `--filter` with `path::name` or `path:line` runs the tests that match both. The part behind the path had no effect (#1568)
- `--rerun-failed` with paths replays only the failures in these paths, or runs all their tests when none failed there. It ignored the paths and replayed every failure (#1568)
- With `--strict`, an `ERR` trap that a test sets also runs for commands in functions and in `$(...)`, as with `set -E`. Up to Bash 4.0, a test that uses `set +e` finds 0 in `PIPESTATUS` after a command that fails (#1587)
- On macOS with Bash 3.2, the snapshot of a test with an accent in its name gets the same file name as on other systems, with `_` for the accent. Record it again, or rename the file (#1577)

### Added

- An error about a name that does not exist suggests the one that was meant, for example `assert_equal: command not found, did you mean 'assert_equals'?`. In tests, this covers assertions, also the ones of bats-assert and shunit2, the helpers of bashunit, functions of your project and data providers. On the command line, it covers options, paths, subcommands and `bashunit assert` (#1571)
- Long options also take their value behind `=`, as in `--filter=login` (#1571)
- A run ends with a list of functions that look like a test or a hook but do not run, such as `testLogin` or `setUp`, with the name that works. A run was green without them (#1569)
- A run without tests says why: the options that left them out, such as `--exclude-tag slow`, a name that does not exist, with the closest one, or that there is no file that ends in `test.sh` or no function that starts with `test_`. `bashunit init` creates an example (#1576)
- `--id path::function` runs one exact test function. Failure summaries print a rerun command to copy, and JSON discovery and results include the ID. `bashunit watch --id` reruns the test after each edit, even after a failure (#1489)
- `--list` and `--dry-run` print JSON with `--output json` (#1490)
- JSON reports include the run outcome and the failing assertion's location. Invalid arguments are reported as JSON too (#1491)
- JSON reports have both values of a failed comparison, in `expected` and `actual` (#1584)
- An [extension for VS Code](https://github.com/TypedDevs/bashunit/tree/main/editors/vscode) that runs the tests from the Test Explorer and shows both values of a failed comparison (#1584)
- The JUnit, JSON and TAP reports say why a test was skipped, or what is left to do in one with `bashunit::todo` (#1581)
- A `bashunit` hook for the [pre-commit](https://bashunit.com/installation#pre-commit) framework blocks a commit when a test fails (#1467)
- A [guide](https://bashunit.com/migrating-from-bats) to move a bats suite to bashunit, with a script that rewrites the tests, `tools/bats-to-bashunit.sh` (#1585)
- A skip in `set_up` skips the test, and one in `set_up_before_script` all tests of the file, for example `bashunit::skip_unless_command docker`. The first failed the test, and the second stopped the whole run or had no effect. A benchmark file can be skipped like this too (#1587)
- A skip in a data provider skips the test. Its message was a row of data, and the test ran with it (#1592)
- The line `# bashunit: errexit` at the top of a test file ends each of its tests and hooks at the first command or assertion that fails, as with `set -e`. Unlike `--strict`, it is for one file, and it allows unset variables (#1587)

### Changed

- `--parallel` works on every Linux, such as Amazon Linux, Fedora, RHEL, openSUSE and NixOS. Without `apt` or `apk` on the system, the tests ran one after another (#1573)
- A shell error says what went wrong and where, and the summary shows that line of code, for example `kubectl: command not found` at `src/deploy.sh:14`. It named the line of the test function and showed the assertions of the test instead (#1565)
- A test that runs into its timeout shows the last command it started, the line, and what it printed until then, also its failed assertions. Only the timeout itself was reported (#1575)
- With `--strict`, a test that a failing command ended names that command and its line, for example `The command 'grep -q ready app.log' failed with exit code 1`. It said that the last command failed, at the first line of the test (#1587)
- A failing row of a data provider shows its values like a passing one, for example `✗ Failed: Adds ('2', '2', '5')`. So does a row with an error, and one that is skipped, incomplete or risky. Values are cut after 40 characters or the first line, also in passing rows (#1570)
- The reports name each row of a data provider, for example `Adds ('2', '2', '5')`. All rows had the same name, and GitLab only shows the first of several tests with one name (#1581)
- `assert_contains`, `bashunit::fail` and others print a text with several lines as it is, below its label. `assert_contains` cut it to its first line, and a word diff below marked almost everything as different (#1570)
- When two compared values look the same because they differ only in spaces, colors or invisible characters, such as a carriage return, the failure spells them out (#1570)
- Failures read as sentences, for example `Expected 'a.txt'` `to exist, but it does not` instead of `to exist but 'do not exist'`, or `Expected 'git'` `to have been called once, but it was called 2 times`. The duration assertions show how long the command took, `assert_file_exists` says when the path is a folder, and `assert_have_been_called_with` names the expected arguments when the spy was never called (#1576)
- The code below a failure marks the failing line with `>` and shows at most two assertions before and behind it. It showed all assertions of the test (#1576)
- The list of risky tests names each test (#1576)
- `assert_contains` and the assertions about the start or the end of a text say so when the part seems to be there and only colors, spaces or invisible characters differ (#1576)
- `bashunit init` says how to run the tests. The workflow that it writes follows the major version of the bashunit you have, so it does not stay on `v0` after 1.0 (#1577)
- `bashunit upgrade` ends with a link to what changed (#1577)
- The `message` of a failure in a JUnit report holds the whole reason in one line, such as `Expected 'a' but got 'b'`. It ended after `Expected 'a'` (#1570)
- The list of recorded calls under a failed spy assertion cuts calls with more than 500 characters (#1570)
- Suites with many test files run faster. On Bash 3.2, 100 files with one or two tests each take about 30% less time sequentially and 45% less in parallel. Files with more tests gain less (#1488, #1546)
- `--filter` needs about a third less time in a suite with 500 files (#1568)
- Long texts are fast on Bash 3, which every Mac ships: a test or a hook that prints a lot, a failure with a long text, its reports, and a spy that gets a long argument. There, a passing test that prints 2,000 lines took about 15 seconds of CPU time and now takes 0.2 (#1566)
- A failing test with a few KB of text is up to 0.2 seconds faster on every Bash version, because its result is read without searching in that text (#1580)
- Test help opens with commands to copy for common workflows and groups options by task (#1492)
- zsh completion describes each `bashunit test` flag with the text of `--help`, and no longer requires a value after `--coverage-report`. Completions, help and the options table in the docs come from one list, `tools/cli-flags.tsv` (#1501)
- `assert_true` and `assert_false` suggest the `eval ` prefix when a quoted argument with spaces is not a command (#1469)
- The [globals guide](https://bashunit.com/globals) shows how to load files and run tests relative to the test file's directory (#1468)
- The release script tests the standalone file before tagging, and npm gets it only after it passed on Linux and macOS (#1498)
- `bashunit learn`, removed in 0.50.0, no longer prints a notice and counts as a test path like any other unknown argument (#1499)

### Fixed

#### Assertions and mocks

- `assert_less_than`, `assert_greater_than` and their `_or_equal_` forms compare decimals and reject non-numeric values with one usage error. `assert_array_length` and `assert_line_count` do the same for non-numeric expected values (#1473)
- A test can mock `read` without hanging the run, for example in a file with a `tear_down` (#1555)
- A failed spy or snapshot assertion skips the assertions behind it, like every other assertion, and none of them runs behind a failed one. So a test that already failed no longer records a snapshot (#1587)
- A failed spy assertion in a helper function shows the name of the test. It showed the name of the function (#1587)
- Doubles of similar names, such as the command `docker-compose` and a function `docker_compose`, are independent. They shared their recorded calls and their original (#1577)
- On the Bash 3.2 that macOS ships, a name with an accent can be mocked and spied (#1577)

#### Test results

- A passing test that sets its own `EXIT` trap, also through a function that it calls, runs `tear_down` and counts as passed. It counted as risky, as did a passing test whose `tear_down` calls `exit` (#1553)
- A passing test no longer fails in a sequential run because it prints `killed`, `segmentation fault` or `cannot allocate memory`, or in a parallel run because a background process that it leaves behind prints something late (#1552)
- On macOS, `bashunit::temp_dir` and `bashunit::temp_file` return a path without `//`, which is the same as `$PWD` after a `cd` (#1587)
- A script that a test starts with Bash in POSIX mode no longer prints `error importing function definition for 'bashunit::check_os::nproc'` and four similar lines (#1587)
- A test can set `PATH` to see what its code does without a command. Such a test ended with `base64: command not found` when it failed, was skipped or set its own title (#1581)
- A killed test no longer leaves its temporary files behind (#1553)
- On Bash 5.2 and newer, `tear_down` no longer runs again for every process that a test stops right after starting it (#1561)
- A test file that sources a script and prints something while it loads no longer stops the run with `syntax error in expression` (#1551)

#### Hooks and signals

- The message of a failed hook is shown when it does not end with a newline, for example from `printf`. Only `Hook 'set_up' failed with exit code 1` was left of it (#1565)
- What `set_up` or `tear_down` prints before it calls `exit` is shown as the reason of the failure. It was lost, and a failure in `set_up` pointed to a file that cannot be sourced (#1575)
- On Bash 3.2, a hook can handle a function that fails in a command substitution, as in `version=$(get_version) || version=none`. `version` stayed empty (#1587)
- Before Bash 4.4, a command that fails in `<(...)` no longer disturbs the hook around it, for example `done < <(grep x file)` without a match. In `set_up_before_script`, the rest of the run started a second time, and `tear_down` failed (#1587)
- A hook ends when a function that it calls fails. It was reported as failed, but its other commands still ran (#1587)
- On Bash 4.4 and newer, a file hook that uses `set -e` and fails no longer stops the run. Only its file fails (#1587)
- On Bash 3, `bashunit::skip_if` and `bashunit::skip_unless` no longer fail a hook when their condition is false (#1587)
- A test with `# @skip` runs neither `tear_down` nor its data provider, and counts once. A provider that failed also failed the test (#1587)
- A skip or `bashunit::todo` in a helper function shows the name of the test. It showed the name of the function (#1587)
- Ctrl-C, SIGTERM and SIGHUP during a file hook stop the run, after the file's `tear_down_after_script`. The hook only failed, and the next file started (#1551)
- After such a signal, a command that fails in `tear_down_after_script` ends the hook, as in a normal run. The hook went on, so a failed `cd` followed by `rm` could delete files in the wrong folder. With `--watch`, every hook but `tear_down` went on like this (#1551)
- A signal while `tear_down_after_script` runs lets it finish before the run stops (#1551)
- After such a signal, `tear_down_after_script` still finds what the file has started, such as a server. bashunit stopped it first, so a `kill "$SERVER"` in the hook failed. A server that ignores the signal no longer keeps the run from ending (#1583)
- Ctrl-C and SIGTERM end a parallel run at once. On Linux, and with Bash 5.3 on macOS, this took 2 seconds (#1583)
- On Bash 5.3, the version of Ubuntu 26.04, these signals always end a run. In rare cases it never ended, and filled the terminal or the log with `wait: pid 123 is not a child of this shell` (#1583)
- `bashunit bench` handles these signals like a test run, `tear_down_after_script` included (#1551)
- `set -e` in a file hook, or in a script that it sources, no longer ends a `--strict` run without a summary or keeps Ctrl-C from running the teardown (#1551)
- An `ERR` trap that a test file sets with `set -E` no longer fires on bashunit's own commands or in the tests of other files, where it could end the run (#1551)

#### Reports, lists and suites

- An error prints its output line by line, and what `set_up` prints stays on its own line. It was one long line that held the error twice (#1565)
- A failed assertion that quotes a shell error, such as the captured output of a script, is no longer reported as an error too (#1565)
- A test that only ends with a non-zero exit code says so. The reason was empty (#1565)
- A failure shows a text that contains `[failed]`, `[skipped]` or `[incomplete]` as it is. These words were replaced by a line break (#1566)
- An error in `set_up_before_script` or `tear_down_after_script` no longer points to a test of another file, and a test file with a syntax error says `Cannot load the file` instead of `Source` (#1565)
- `at <file>:<line>` under a failure points to the failing line in the test body. For assertions inside helpers, it also shows `in <helper> at <file>:<line>` (#1466)
- A failed assertion in `set_up` or `tear_down` has the name of the test, and `at <file>:<line>` points to the line in the hook. It was called `Assert same`, for example, and pointed to the first line of the test (#1592)
- A failed assertion in `set_up_before_script`, in `tear_down_after_script` or outside any function points to its line. It pointed to a test, sometimes of another file (#1592)
- `--output tap` keeps a number at the end of a name. `test_http_404` was printed as `Http` (#1570)
- `--output tap` shows the reason of `bashunit::todo` behind `# TODO`. It was a part of the name (#1576)
- `--output tap` prints one valid report in a parallel run. Every test had the number 1, the plan was `1..0`, and the lines of two failures could mix (#1581)
- `--repeat` says in the failure itself which run failed, also in the summary. With `--simple`, such a test was an `F` too many, and one that failed after `bashunit::skip` an `S` (#1581)
- `--output tap` has one line for each test. A test with a failed assertion and an error was there twice, `--repeat` added a line for each failed test, and `--failures-only` left out all tests (#1581)
- `prove` and other TAP readers understand the reports. `--output tap` wrote the text of a failure as invalid YAML, where `prove` stopped reading, and `--report-tap` as one long line. Now it stands there line by line, together with what the test printed (#1581)
- `--pass-with-no-tests` also works with `--output junit` (#1581)
- With `--no-color` on Bash 5.0 to 5.2, a skipped test whose reason ends with a byte that is not UTF-8 is in the output. Its line was empty (#1581)
- With `--output json`, `junit` and `tap`, stdout only has the document. What a test file or a bootstrap file prints while it loads stood in front of it, and with `junit` and `tap` also what `--verbose`, `--rerun-failed`, `--snapshot-report-unused` and `--snapshot-prune` print. So nothing could read it (#1581)
- The lists of skipped and incomplete tests show backslashes as they are, for example in `C:\new` (#1570)
- `bashunit watch` reacts to changes for `a_test.sh::test_one` and `a_test.sh:12`, for every path when there are several, and for `src/`, like `bashunit test --watch`. It ran once and then missed them (#1574)
- `bashunit watch` no longer ends when an editor replaces the file it watches, when this file is gone for a while, or when `inotifywait` or `fswatch` fails, for example because Linux limits how many files can be watched. In the last case, it says why and looks for changes itself (#1577)
- A test that prints a byte that is not UTF-8, such as an accent in Latin-1, no longer makes the JUnit or JSON report unreadable. On macOS, the report lost the text of that test instead. Such a byte is a `�` in all reports (#1577)
- Report and coverage flags reject an existing shell script as their destination, so a missing flag value cannot overwrite a test file (#1475)
- `--snapshot-prune` no longer deletes the snapshots under the current directory when the run selects no test files (#1528)
- Two runs that end at the same time in one folder no longer garble the list for `--rerun-failed` (#1562)
- In a parallel run, a hook that deletes the temp folder of bashunit no longer keeps the next test file from running (#1575)
- `bashunit init` starts a new line in a settings file whose last line has no line end. Its setting became a part of that line (#1577)
- After `bash bashunit`, the rerun command under a failure is `./bashunit test --id ...`. Without the `./`, a shell did not find it (#1577)
- Named suites keep their configured paths when another option takes a value, such as `--filter probe` or `--changed HEAD` (#1540)
- A link to a folder works as the path of the run, also when a pattern in quotes such as `'tests*'` matches it. bashunit found no tests behind it (#1577)
- `path:line` runs the test at that line and no other. It also ran tests with a longer name, and picked another test for a name with `::1::` or a definition without `()` (#1567)
- The settings of a benchmark, such as `# @revs`, work without the `function` keyword (#1567)
- Coverage sees the end of a string such as `$'it\'s'`. The lines behind it counted as covered together, up to the next quote (#1571)
- Coverage no longer counts the first line of a function as one that never ran. It did for `function build {`, with a comment behind the `{`, with a body in `( )`, and for names with a dash, a dot or an accent, such as `deploy-app() {`. The list of functions has such names now, and no longer the command of `mkdir {src,lib}` (#1591)
- Coverage counts the commands of a `$( ... )` or `<( ... )` with several lines where they stand. They counted as not covered, and as many lines behind the statement as covered. A line such as `x=$(` counts too when the statement ran (#1582)
- `--list`, `--dry-run` and `--list-tags` print only the list to stdout. What a test file prints while it loads, the settings of `--verbose` and the notice of `--rerun-failed` go to stderr. A listing no longer waits for a process that a test file starts while it loads (#1554)
- Times are right on a Linux with BusyBox and without `apk`, in a Bash older than 5. bashunit took seconds for nanoseconds there (#1573)
- What a test file or a data provider prints to stderr is shown once. bashunit left it out, or printed it twice when it had to load the file to count its tests (#1575)
- In a parallel run, the lines of two tests that fail at the same moment no longer mix (#1575)
- In a parallel run, a `tear_down_after_script` that stops a process no longer prints lines such as `[1]+ Terminated sleep 1` (#1575)

#### Bash 3.0

Bash 3.0 reports a failing command as a success while `pipefail` is on, and bashunit turned it on at startup (#1549).

- `install.sh` stops when the download fails. With checksum verification turned off, it installed the partial file
- `--changed` names a git ref that does not exist. It said `No tests found`
- `bashunit init` leaves `pipefail` out of the bootstrap file it writes, where it hid a failing command. bashunit already sets it on every other version
- The Bash completion script loads without a syntax error
- Data providers and mocks work for a function with `::` in its name, such as `lib::rows` (#1567)

### Security

- Each user gets a private scratch directory, `bashunit-<uid>` in `TMPDIR` or `/tmp`. bashunit rejects it when it is a symlink, or when another user owns it or can write to it. You can delete the shared `bashunit` directory of older versions (#1471)
- `bashunit upgrade` verifies the release checksum before it replaces the binary, with the same `BASHUNIT_VERIFY_CHECKSUM` rules as `install.sh` (#1472)

## [0.53.0](https://github.com/TypedDevs/bashunit/compare/0.52.0...0.53.0) - 2026-11-08

### Added

- Homepage example covering a Bash function, test, run command and passing output
- Release posts for 0.43.0 through 0.52.0, including the 0.50.1 cleanup patch

### Changed

- Faster indexed lookups for large provider and annotation maps on Bash 3.0 and newer (#1392)
- Common patterns moved under Writing Tests; Quickstart links to function and script testing recipes
- Shorter guides, reference pages and release posts
- Faster project test suite: fewer repeated bashunit runs, and contributor docs use `make test/parallel`

### Fixed

- Release preflight checks the repository API through the authenticated GitHub CLI instead of requiring access to the GitHub homepage

#### Assertions and doubles

- Date assertions reject trailing text on macOS and handle colon-separated timezone offsets consistently across platforms (#1404)
- `assert_string_not_starts_with` joins all haystack arguments and labels failures with the test name, matching its siblings (#1403)
- `assert_matches` and `assert_not_matches` accept patterns starting with `-` and fail when grep rejects a pattern (#1398)
- `assert_files_equals` and `assert_files_not_equals` name missing paths and fail when either file is absent (#1397)
- Snapshots record and update `-n`, `-e`, `-E` and combined echo flags literally (#1402)
- Spies keep multiline arguments in one call, including comparisons and failure logs (#1399)
- Call argument assertions reject uncalled spies and missing call indices (#1400)
- `bashunit::unmock` restores functions replaced by spies, mocks or mock sequences (#1401)

#### Setup and selection

- `install.sh` and `upgrade` preserve installed binaries after failed or empty downloads; installation also preserves them after checksum failures (#1406, #1407)
- `install.sh` resolves relative destinations from the caller's directory and reports the resolved path (#1408)
- `install.sh` rejects prefixed or incomplete versions instead of treating them as directories (#1409)
- `init` quotes bootstrap and test paths containing spaces in `.env`. Generated workflows preserve whitespace in test paths without a committed `.env` (#1411, #1425)
- `.bashunitrc` suite options are not exported; global settings before and after suite sections still apply (#1410)
- Include, inline and exclusion filters preserve `test_` within names such as `latest_version` (#1414)
- `--debug` preserves existing test files and directories instead of treating them as trace files (#1405)

#### Test discovery and execution

- Annotations, tags, header counts and duplicate checks support functions without parentheses (#1422)
- Duplicate checks catch definitions with next-line opening braces instead of losing the first definition (#1421)
- Echo providers preserve `#` and parentheses, report malformed rows and keep later rows. Quoted values preserve carriage returns on Windows (#1419)
- SIGTERM and SIGHUP run teardown hooks, stop parallel workers, remove scratch files and exit with status 1 (#1417)
- Parallel results and hook output stay separate for paths differing by slashes and underscores (#1416)
- Relative hidden paths are counted and keep separate results from matching visible paths (#1393)
- Passing many test files by name no longer leaks two open files per path, which crashed macOS Bash 3.2 at about 126 files (#1461)

#### Reports and reruns

- Sequential `--stop-on-failure` writes requested reports and updates the rerun cache for executed tests (#1415)
- Passing file or filtered runs preserve failure-cache entries for unexecuted tests (#1418)
- Coverage paths are checked before tests run; failed LCOV or HTML writes fail the run (#1412)
- TAP keeps titles containing line breaks on one result line (#1413)
- Failure source context stays within a one-line test instead of listing the next function's assertions (#1420)

#### Documentation

- Homepage logo respects reduced motion and stops tracking the pointer after navigation
- Primary buttons use dark text in both themes, including hover and active states
- Quickstart commands match `install.sh` and project or global npm installs

## [0.52.0](https://github.com/TypedDevs/bashunit/compare/0.51.0...0.52.0) - 2026-10-11

### Changed

- Sequential multi-file runs reuse provider and annotation metadata for unchanged test files up to 512 bytes (#1372)
- Parallel reports avoid per-row base64 processes while preserving values and completion order (#1371)
- Data providers avoid per-argument base64 processes while preserving quoting, empty values and parser isolation (#1370)
- JSON reports avoid per-field processes for ordinary filenames, test names and empty messages while preserving escaping (#1369)
- Contributor instructions share task-specific context and model tiers for Claude Code and Codex through a pinned agnostic-ai npm development dependency; shorter workflows align review and release checks with the current code (#1387)

### Fixed

- Releases update and commit project versions in both npm lockfiles and restore them on rollback
- Concurrent provider rows own separate temporary files, even with identical arguments (#1379)
- Synchronous provider rows retain separate results in parallel runs, so later passing rows cannot hide failures (#1377)
- Late timeout signals no longer interrupt `tear_down`; the watchdog still bounds hanging cleanup (#1376)
- Piped parallel output no longer waits for an inactive spinner's sleep process (#1368)
- Cancellation regression checks distinguish exited test bodies awaiting reaping from running cleanup (#1385)
- Bash compatibility checks scan only shell source files, excluding generated contributor instructions (#1387)
- Skipped macOS and Windows acceptance CI jobs have readable names, with shard labels in test steps
- Linux CI installs the standalone build optimizer required by beta installer acceptance tests (#1383)

## [0.51.0](https://github.com/TypedDevs/bashunit/compare/0.50.1...0.51.0) - 2026-09-18

### Changed
- Performance: a `--parallel` run on a shell without `EPOCHREALTIME` no longer forks `perl` once per test. The clock probe resolved inside a command substitution, so the resolved value died with it and every worker re-probed: 502 `perl` execs for a 500-test file, now 2. It happened even with per-test timing off, since deciding that timing is off is what asks whether the clock is expensive. Fixed by #1358; this adds the guards that keep it fixed (#1353)
- A helper can ship a faster body for a newer Bash and keep the Bash 3.0 one as a fallback, chosen once at load time. The floor does not move: 3.0 keeps working and keeps being tested. The compatibility rules now record each construct's minimum version instead of only banning it, and allow one inside a matching version gate, never for a construct that is a parse error on the floor. See `adrs/adr-013-bash-version-gated-fast-paths.md` (#1352)
- Performance: a file defining `set_up_before_script` or `tear_down_after_script` costs about 5.6ms less on Bash 3.2, and a test rendered with `--show-execution-time` about 0.74ms less. Four clock reads per file and the per-test padding no longer go through a capture subshell (#1348)
- Performance: startup is faster on suites of plain test files. Printing "Running N tests" sourced every file a second time and re-ran every data provider before the run began. A file whose functions the provider scan can already see is counted from that scan instead: over this repo's 241 files the counting pass went from 1.72s to 1.51s, and 124 of them no longer source or run a provider twice. Files with a data provider, a heredoc, a multi-line string, an `eval`, a nested `source` or a conditional definition keep the old path, so the count can never disagree with the run (#1347)
- Performance: a sequential run is about 0.7ms faster per test, taking a 500-test file from 2.75s to 2.40s on macOS arm64, bash 3.2. A test's `<file>:<line>` is resolved on demand instead of forking a subshell per test to read it (#1346)
- A standalone `bashunit assert <fn> ...` no longer reports a source location belonging to another process. Launched from inside a test, it inherited that test's exported location and printed it as its own (#1346)
- Performance: a test in a file that defines `set_up` or `tear_down` is about 2.6x faster, 14.1ms to 5.4ms per test on macOS arm64, bash 3.2, which brings it level with a hookless test. Each hook minted its output file with `mktemp` and removed it with `rm`, and the ownership marker that left behind made the runner sweep the test's temp files at exit: five forks per test, even for a test that created no temp file (#1345)

### Fixed
- The deprecation warning for the old `--assert` option names the invocation you typed: `bashunit -a`, `bashunit --assert` or `bashunit test --assert`. It always said `bashunit test --assert`, because `bashunit -a` reaches that path through the inferred `test` subcommand, so it read like a warning about a command you never ran (#1366)
- `assert_contains_ignore_case` documents what it actually guarantees: ASCII case folding. Whether `ñ` matches `Ñ` depends on the shell version, the locale and which `tr` the system ships. Behaviour is unchanged (#1351)
- A test function whose name another selected name starts with is no longer rejected as a duplicate. `test_a` alongside `test_ab` read as one name twice, which made the whole file select nothing (#1347)
- Coverage counts every line of a multiline statement: array literals, quoted strings, heredocs, backslash continuations. An array written one element per line cost one uncovered line per element, and on Bash 3.x the whole array read as uncovered. A parent statement's hits no longer mark commands inside command or process substitutions as covered (#1338)
- `--exclude-filter` keeps a comma as part of the test function name. The value was split at the comma, so `--exclude-filter 'test_a,{b}'` also excluded `test_a`. Repeat the flag to exclude several names. `BASHUNIT_EXCLUDE_FILTER` stays comma-separated (#1340)
- A `--parallel` run no longer replays bash's `child setpgid` warning as the stderr of a file that wrote nothing. The child sets its process group first, so only the message was ever wrong (#1344)
- A timed-out test finishes its `tear_down`. The watchdog allowed a flat 0.3s between SIGTERM and SIGKILL, which a loaded machine missed in about one parallel full-suite run in three. It now polls for the body to exit, capped at 2s (#1344)

## [0.50.1](https://github.com/TypedDevs/bashunit/compare/0.50.0...0.50.1) - 2026-08-22

### Fixed
- `tear_down_after_script` runs when `set_up_before_script` fails, so it can release file-scoped resources acquired before the failure (#1318)
- Under `--parallel`, `tear_down_after_script` runs after the file's own tests instead of alongside them, so a fixture it releases stays alive for the tests that read it. The same file no longer passed sequentially and failed in parallel (#1320)
- `--stop-on-failure` runs `tear_down_after_script` for the file it halts in, so a sequential run releases what `set_up_before_script` acquired before the halt (#1321)
- `bashunit bench` runs `tear_down_after_script` before it aborts on a malformed annotation, so the file releases what `set_up_before_script` acquired (#1322)
- Ctrl-C runs `tear_down_after_script` for the file it interrupts in a sequential run, so a file-scoped resource is released. A second Ctrl-C now ends the run even if that hook never returns (#1323)
- A test killed by `--test-timeout` runs its `tear_down`, so a per-test resource is released. Best effort within the watchdog's grace before it sends SIGKILL, so a hook cannot outlive the timeout it cleans up after (#1324)
- A test file that fails to source sweeps its script temp files, so a `bashunit::temp_file` it created at top level no longer survives the run. `bashunit bench` already did this (#1325)
- A malformed `@timeout` or `@retry` runs `tear_down_after_script` before it aborts the run, so the file releases what `set_up_before_script` acquired. Sequential and `--parallel` both leaked it (#1329)
- Ctrl-C releases what an interrupted `--parallel` run acquired: the file's `tear_down_after_script` and the `tear_down` of a test in flight. The worker that owns the file's hook now handles the signal and reaches its test bodies, which a kill from the parent could not (#1331)
- A malformed `@timeout` or `@retry` fails a `--parallel` run alongside a passing file. The abort happened inside the file's worker and never reached the parent, so the run printed the error and still exited 0, which kept it out of CI (#1335)

## [0.50.0](https://github.com/TypedDevs/bashunit/compare/0.49.0...0.50.0) - 2026-08-18

### Added
- `-u` as the short form of `--snapshot-update`, the spelling jest and vitest both use (#1293)

### Changed
- `--seed <n>` now implies `--random-order`. Replaying a failure with the seed the header printed used to select nothing, so the run came back in defined order and green. An order named explicitly still wins, as in RSpec (#1287)
- Performance: cold start is about 9ms faster, roughly 15%. The colour palette cost one subshell fork per colour, and every invocation paid it — `--version` included (#1285)
- Performance: a `--parallel` run writing a report is about 1.9x faster and uses 1.8x less CPU. Each result row cost fourteen `base64` forks per test, so `--log-junit` cost several times more than running the tests (#1289)

### Fixed
- `--output json` and `--output junit` are no longer corrupted by console text on stdout, which left the document unparseable. Four sources: an empty `--parallel` selection (#1295), the blank line after a `tear_down_after_script` (#1297), the duplicate-function abort, and a `--parallel` worker's stderr replay (#1299)
- `--parallel` reports no longer count a file-level hook failure twice. JSON, JUnit, HTML and Markdown listed it as two failed tests while the console summary of the same run said one (#1301)
- `bashunit bench` exits non-zero when a benchmark file fails to source or its `set_up_before_script` fails. It printed the error and exited 0, so the failure never reached CI, and a syntax error silently dropped every `bench_` function after it (#1303)
- `--output tap` escapes `#` in a test description, as `--report-tap` already did. A failing test titled `... # SKIP ...` reached the consumer as a skip and left CI silently (#1309)
- `bashunit watch` no longer takes an option's value as the path it polls: `watch --tag slow tests/` polled a directory named `slow`. Options may now appear in any position (#1291)
- The JUnit report escapes the file path; a name holding `"`, `&` or `<` closed the attribute early and the document stopped parsing (#1313)
- The Cobertura report escapes XML metacharacters in a path, so GitLab, Azure and Jenkins render coverage instead of silently showing nothing (#1311)
- GitHub Actions annotations encode `:` and `,` in their property values; a comma in a test title ended the title there and invented a property (#1307)
- A ``` fence in a failure message no longer truncates the `--report-md` summary, which is appended to `$GITHUB_STEP_SUMMARY` (#1305)

### Security
- A test file's path is no longer evaluated as shell. The per-test EXIT trap interpolated the path into the trap string, and a trap body is re-evaluated when it fires, so a filename holding a command substitution executed it — reachable by any run over a tree whose filenames someone else controls, which is what CI does with a checked-out branch. The same mangling meant such a file's assertions never ran and it was reported `risky` instead of failing (#1315)

### Removed
- `bashunit learn`, the interactive tutorial. Nobody used it, and it was broken for most of the nine months it shipped without anyone reporting it. Learning bashunit belongs in the docs at https://bashunit.com, not in a subsystem inside the runner — which is also 6% of the distributable. Calling it now says it was removed and points there (#1256, #1258)
