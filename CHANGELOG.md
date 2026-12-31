# Changelog

Older releases are in the [changelog archive](docs/CHANGELOG-archive.md).

## Unreleased

### Breaking changes

#### Removed

- Settings need the prefix `BASHUNIT_`. Write `BASHUNIT_VERBOSE` for `VERBOSE`, `BASHUNIT_COVERAGE` for `COVERAGE` and so on, in the environment, `.env` and `.bashunitrc`. One line on stderr names the old names that are set, and `BASHUNIT_NO_DEPRECATION_WARNINGS=true` switches it off. bashunit no longer gives the old names a default, so in your tests `$VERBOSE` is not set unless you set it, which is an error under `set -u`. `NO_COLOR` still works (#1613)
- `bashunit test --assert` and `-a` are gone. Write `bashunit assert equals 1 1` for `bashunit -a equals 1 1`. `bashunit assert` takes `--env` and `--boot` now, so `bashunit --env boot.sh -a is_valid x` becomes `bashunit assert --env boot.sh is_valid x`. It loads no other bootstrap file (#1613)
- `BASHUNIT_BENCH_MODE` is gone. Only `bashunit bench` read it, and set it itself. There is nothing to write instead (#1613)
- The undocumented functions `bashunit::check_os::is_busybox`, `is_ubuntu` and `is_nixos` are gone, and the variable `_BASHUNIT_DISTRO`. bashunit did not use them any more (#1611)

#### Failures that used to pass

bashunit reports more failures that it used to hide, so a suite that passed with 0.54.0 can fail now.

- Settings that are on or off, such as `BASHUNIT_COVERAGE` or `BASHUNIT_SANDBOX`, accept only `true` and `false`. With `1`, `yes` or `TRUE`, they were off without a word (#1612)
- Numbers that bashunit cannot use are an error. `--jobs` and `--retry` with a very large number never ended, and `--coverage-min`, `--shard` and `# @timeout` were ignored with one. The largest is 999999999, and 9223372036854775807 for `--seed` (#1612)
- `BASHUNIT_SHARD_INDEX` without `BASHUNIT_SHARD_TOTAL`, or the other way round, is an error. Each runner ran all the tests (#1612)
- `BASHUNIT_BOOTSTRAP` with a file that does not exist is an error, as with `--boot`. The tests ran without it. Only the default `tests/bootstrap.sh` can be missing (#1612)
- A run ends with exit code 1 when it cannot write a report, for example because a test deleted the folder or the disk is full. Only the LCOV and the HTML report of the coverage did (#1612)
- A parallel run ends with exit code 1 and an error when its report does not have all tests, because a test deleted the temporary files of the run. A report without tests looked fine (#1612)
- `BASHUNIT_PROFILE_COUNT` has to be at least 1, and `BASHUNIT_BENCH_BASELINE_TOLERANCE` a percentage. A typo gave an empty table or a tolerance of 0 (#1612)
- `--snapshot-prune` deletes nothing when a test was skipped or is incomplete, or when a test deleted the temporary files of the run. It deleted snapshots that are in use. With `--exclude-filter`, it is an error, as with `--filter`, and so is `--snapshot-report-unused` (#1612)
- A benchmark that returns another status than 0, for example because a command does not exist, fails the run and is not measured. The reports have it as well: `failed` in JSON, `<failure>` in JUnit XML (#1612)
- The assertions about a spy fail when the test deleted the file with its calls. `assert_not_called` passed (#1612)
- On a system without `perl`, an empty value no longer matches every snapshot with a placeholder. `assert_match_snapshot ""` passed for `a::ignore::b` (#1612)
- A benchmark whose average is above its `@max_ms` ends the run with exit code 1, as the docs say. It was only red in the table (#1612)
- For benchmarks, `@revs=0`, `@its=0`, `@revs=1e3` and `@max_ms=9.9.9` are an error. They measured nothing, or something else (#1612)
- `--coverage-diff` and `--changed` with a ref that has no common commit with `HEAD`, as in a shallow clone, are an error. Nothing counted as changed, so the coverage was 100% and hardly any test ran (#1612)
- A double from `set_up_before_script`, or from the top level of a test file, ends with the file, as the docs say. It stayed active in the files behind it. For doubles in all files, use a [bootstrap file](https://bashunit.com/configuration#bootstrap) (#1595)
- Assertions no longer use the doubles of a test, or programs that it puts first in `PATH`. With a double of `diff`, `ls` or `jq`, some passed for the wrong reason (#1596)
- A failed assertion in a bootstrap file ends the run with exit code 1. At the top level of a test file, one in a `( )` or behind a pipe fails the run (#1604)
- With `--strict` on macOS, a test fails at `source missing.sh 2>/dev/null`, also with `|| true` behind it. Before Bash 4.2, a test ends there, and it passed (#1596)
- `assert_equals` and `assert_not_equals` ignore newlines in every text, as the docs say. They counted in a text with a backslash or more than 1,024 characters (#1598)
- On macOS, `assert_equals`, `assert_match_snapshot_ignore_colors` and `assert_string_not_matches_format` no longer pass by mistake for some texts with a byte of another encoding, such as Latin-1 (#1598)
- Date assertions fail on every system for a date that does not exist, such as `2023-02-30`, for a blank one and for a time zone such as `+15:00` (#1598)
- Without `bc`, number assertions such as `assert_less_than` and `assert_within_delta` use all digits. They used only 16, too few for times in nanoseconds (#1598)

### Changed

- `# data_provider` without the `@` is deprecated. It still works, and a run warns once on stderr with the first place. Write `# @data_provider` (#1613)
- A failure of `assert_equals` shows the lines of a short text, as it did for a long one. They were joined to one (#1600)
- Reports of a parallel run list the tests in the order of the files, and the HTML report has one table per file again (#1594)
- For a flaky test, the JUnit report and the annotations of GitHub say `on retry 1` and no longer `after 1 retries` (#1603)
- `exec >file` at the top level of a test file no longer moves the output of the whole run. In a bootstrap file, it still does (#1604)

### Performance

- On macOS with its Bash 3.2, a run of 100 tests with a JUnit report takes 1.3 instead of 5.2 seconds of CPU time, and with another report about a third less (#1594)
- The standalone file is 26 KB smaller (#1597)

### Fixed

#### Assertions and data providers

- On macOS, a busy parallel run no longer misses a failed assertion in a subshell now and then (#1604)
- `assert_exec` fails when there is no file for the output, for example on a full disk. The command did not run, and `--exit 1` passed (#1600)
- `assert_json_contains` finds a string with the text `null`, and no longer depends on an exit status that Git Bash can lose (#1598, #1600)
- `$(assert_same 1 2)` captures the whole text of the failure in each output mode. With `--simple`, `--no-progress` or `--output`, it was one letter or empty (#1604)
- Data providers keep control characters, such as those of colors, next to `&`, `|`, `;` or `*`, and the empty values at the end of such a row (#1594, #1598)
- On Bash 3.2, the one of macOS, a `~` in `bashunit::data_set` is no longer the home folder (#1598)
- `bashunit::todo` in a data provider no longer becomes a row of its data (#1604)

#### Doubles and sandbox

- Doubles of common programs, such as `awk`, `cat`, `date`, `rm` or `sleep`, no longer end the run, lose its tests with `--parallel`, fail a file with `--test-timeout`, or change an assertion or the text of a failure (#1594, #1596)
- With `--sandbox`, the JSON assertions and those of folders work without `--sandbox-allow jq,ls` (#1596)
- On Windows, `--sandbox` blocks programs such as `curl.exe` when a test calls them as `curl` (#1595)
- A run with `--sandbox` ends with an error when the sandbox cannot be created, for example on a full disk. The tests ran without it (#1611)

#### Reports and output

- Reports and the summary have every failed assertion, also next to a shell error or a timeout, and at the top level of a test file (#1603, #1604)
- The JSON, JUnit and GitHub reports say why the first attempt of a flaky test failed, also when it was a shell error, a timeout or an exit code (#1603)
- In the JSON report, `expected` and `actual` always belong to the line of `failure_location` (#1603)
- With `--simple`, `--no-progress` or `--output`, a failed assertion in a data provider or in a hook of the file says what it expected (#1604)
- With `--output`, the error of a test file that ends the run goes to stderr. It was on stdout, in place of the document (#1604)
- The JUnit report of benchmarks is valid when their path has an `&` (#1594)
- On macOS, the lists of failed and skipped tests no longer end at a byte that is not valid UTF-8, and on Bash 3.2 the `Rerun:` line keeps letters such as `ß` (#1598)
- In a parallel run with Bash 4.1 or newer, the HTML coverage report names the right tests for each line. When two files ran at the same time, it could name a test of the other file (#1612)
- The HTML coverage report no longer names a test for the lines that only `set_up_before_script` or `tear_down_after_script` ran. In a sequential run, it was the last test before them (#1612)
- Coverage does not count a `case` pattern with a parenthesis in it, such as `(a)` or `@(a|b))`, or one over several lines. Such a line never runs, so the percentage was too low (#1607)
- Coverage does not count an empty arm of a `case` on one line, such as `*) ;;`. It has no command, so it never ran (#1607)
- When coverage cannot count the lines that ran, or read a folder of `--coverage-paths`, it says why. The report only showed 0%, or left out the files (#1611, #1612)

#### Signals and cleanup

- When a signal such as Ctrl-C stops a parallel run, `tear_down_after_script` runs once and to its end (#1606)
- After Ctrl-C, no server stays behind on Bash 3.0, or when a test deleted the temporary files of the run, and `tear_down_after_script` calls `exit` (#1612)
- After Ctrl-C, a server that ignores the signal is stopped also when `tear_down_after_script` calls `exit` (#1597)
- A run deletes all its temporary files, also after Ctrl-C, and a late signal no longer prints that the scratch directory disappeared (#1597, #1606)

#### Command line

- In `.bashunitrc`, a comment, spaces or a Windows line end behind the value of a `BASHUNIT_` setting no longer switch it off (#1612)
- In a `[suite:...]` section of `.bashunitrc`, a comment behind a value is ignored. It became part of the value (#1612)
- `BASHUNIT_PARALLEL_JOBS=auto` works like `--jobs auto`, also in `.env` and `.bashunitrc`. It was an error, although `.env.example` names it (#1612)
- Numbers with leading zeros are decimal, so `--shard 08/09` works, and `--shard 1/012` is `1/12` and no longer `1/10` (#1612)
- `bashunit watch` goes on when the bootstrap file cannot be loaded, and runs the tests once it is repaired (#1604)
- With `--boot <file>`, the file no longer gets the options of bashunit as its arguments, so `${1:-production}` is `production` and not `--boot` (#1604)
- On a system without `base64`, a failed test shows its message. bashunit uses `openssl` there, and names `base64` as missing when there is none (#1612)
- Without `awk`, `cat`, `grep` or `mktemp`, bashunit names the missing program. It ended with exit code 1 and no message (#1612)
- Two runs in the same folder no longer print `.bashunit/last-failed: No such file or directory` now and then (#1612)
- `--rerun-failed` says when it cannot read the list of failed tests. It ended with exit code 1 and no message (#1611)
- `install.sh` says why a download failed (#1611)

#### VS Code extension

- The label at a failed line of the [extension](https://github.com/TypedDevs/bashunit/tree/main/editors/vscode) says what went wrong, and each failed assertion has its own (#1602)
- The extension lists the same tests as `bashunit --list`, also behind a `<<EOF` in a text or a `$((1 << BITS))`, and no functions that are only text (#1602)

## [0.54.0](https://github.com/TypedDevs/bashunit/compare/0.53.0...0.54.0) - 2026-12-23

### Breaking changes

bashunit reports failures that it used to hide, so a suite that passed with 0.53.0 can fail now.

#### Failures that used to pass

- Failed assertions count in subshells: in `( ... )` and in a loop behind a pipe, such as `list_files | while read -r file; do assert_file_exists "$file"; done` (#1578)
- Failed and misused assertions count in `set_up_before_script`, `tear_down_after_script`, data providers and outside of functions, and in a test that sets an `EXIT` trap, calls `exec` or has an `exit` in its `tear_down` (#1551, #1553, #1567, #1592)
- Shell errors such as `Permission denied` or `No such file or directory` fail the test in every language, also in hooks, data providers and scripts that the test calls. [Capture or silence](https://bashunit.com/test-files#shell-errors-in-a-test) the ones you expect (#1559, #1565, #1575)
- A test file with an error at load time fails the run, and `--list` exits with 1 (#1554, #1575)
- Parallel runs fail for shell errors, misused assertions, commands that `--sandbox` blocks, and tests that were killed or got lost (#1551, #1552, #1563)
- `assert_is_file_empty`, `assert_file_not_contains` and the `assert_duration` family fail when the file or the command does not exist. `assert_json_equals` fails when both sides are empty (#1579)
- `assert_file_contains` and `assert_matches` need every line of an expected text with several lines, and `assert_string_matches_format` compares the whole value (#1579)
- A newline at the end of a value counts, so `assert_not_contains $'\n' $'text\n'` fails (#1587)
- `# @skip`, `# @data_provider` and the other annotations work for test names with an accent, a dash or a dot, such as `test_año`. Duplicates of such names are reported (#1567)
- A byte that is not valid UTF-8 no longer hides the text behind it in test files, data providers and assertions (#1547, #1577, #1579)
- On Bash 3.2 (macOS) to 4.3, a hook fails at `TOKEN=$(get_token)` when the command fails. Before 4.2, `--strict` also fails a test at `${name:?}` without a value (#1587, #1588)
- On Bash 3.0, `--strict` sees failures in hooks, and `--coverage-diff` rejects an unknown git ref (#1549)
- In `a_test.sh::test_one b_test.sh:12`, each path selects from its own file, and a name that matches nothing fails the run (#1568)
- `--output tap` exits with 1 when no test ran, and for a flaky test with `--fail-on-flaky`. A test that fails after a skip is `not ok` (#1581)
- Doubles of `exit`, `wait`, `:` and `printf` no longer hide failures (#1560)

#### What you may need to change

- `exit` at the top level of a file or in a file hook fails the run, even `exit 0`. Use `return`, or [skip from a hook](https://bashunit.com/skipping-incomplete#skip-from-a-hook) (#1551)
- `bashunit::mock` returns the text of a here-string or here-document as written. Remove the `\"`, `\$` and `\\` that worked around this, and use `bashunit::mock <command> <implementation>` for `$1` and variables (#1470)
- `[`, `break`, `builtin`, `continue`, `local`, `return` and `shift` can no longer be mocked or spied (#1560)
- An empty value counts as one empty line, so `assert_not_matches '^$' ""` fails and `assert_matches '^$' ""` passes (#1474)
- `--skip-env-file` and `--no-color` work in the released `bashunit` file, where they did nothing (#1549)
- Only functions that start with lowercase `test_` run, also after `shopt -s nocasematch` (#1546)
- A file that several paths name runs once. `--filter` and `--rerun-failed` respect the paths you give (#1568)
- With `--strict`, your `ERR` traps also run in functions and in `$(...)`. Up to Bash 4.0, `PIPESTATUS` has a 0 for a command that fails behind `set +e` (#1587)
- On macOS with Bash 3.2, snapshots of tests with an accent in their name get a new file name. Record them again (#1577)

### Added

- An [extension for VS Code](https://github.com/TypedDevs/bashunit/tree/main/editors/vscode) runs your tests from the Test Explorer and shows the expected and the actual value side by side. It is not in the Marketplace yet (#1584)
- A [guide](https://bashunit.com/migrating-from-bats) to move a bats suite to bashunit, with a script that rewrites the tests (#1585)
- Skips work in `set_up`, `set_up_before_script` and data providers, so `bashunit::skip_unless_command docker` can skip a whole file (#1587, #1592)
- `# bashunit: errexit` at the top of a file ends its tests at the first command that fails, like `set -e` (#1587)
- `--id path::function` runs one test. Each failure prints the command that runs it again (#1489)
- An unknown assertion, helper, option, path or command suggests the one you meant, and `assert_true "ls -la"` suggests `eval` (#1469, #1571)
- A run lists functions that look like tests or hooks but do not run, such as `testLogin` (#1569)
- JSON reports have the outcome of the run, the line of a failure and both values of a comparison. `--list` prints JSON too (#1490, #1491, #1584)
- A hook for [pre-commit](https://bashunit.com/installation#pre-commit) blocks a commit when a test fails (#1467)
- Long options take their value behind `=`, as in `--filter=login` (#1571)

### Changed

- Failures name the command, the line and the helper that failed, in the test or in a hook. A timeout shows what was running (#1466, #1565, #1575, #1576, #1587, #1592)
- Failures spell out spaces, colors and invisible characters when two values look the same (#1570, #1576)
- Failures and reports show the values of a data provider row, such as `Adds ('2', '2', '5')` (#1570, #1581)
- Reports say why a test was skipped or is incomplete (#1581)
- A run without tests says why (#1576)
- `--parallel` works on every Linux, such as Fedora, Amazon Linux and NixOS (#1573)
- `bashunit test --help` opens with commands to copy, and zsh completion describes each option (#1492, #1501)
- `bashunit init` says how to run the tests, and its workflow follows your major version of bashunit (#1577)

### Performance

- A suite with 100 small files takes 30% less time on Bash 3.2, and 45% less with `--parallel` (#1488, #1546)
- Tests that print a lot are fast on Bash 3, which macOS has: 2,000 lines took 15 seconds of CPU time and now take 0.2 (#1566, #1580)
- `--filter` takes a third less time in a suite with 500 files (#1568)

### Fixed

#### Hooks and signals

- Ctrl-C and SIGTERM end a run at once, after `tear_down` and `tear_down_after_script`. The hooks still find the servers that the tests started (#1551, #1583)
- Hooks end at the first command that fails, also inside a function, and the failure shows what they printed (#1565, #1575, #1587)
- `set -e`, an `ERR` trap or a failure in a file hook no longer stops the run or reaches other files (#1551, #1587)
- On Bash 5.2 and newer, `tear_down` no longer runs again for each process that a test stops (#1561)

#### Tests and doubles

- A passing test stays green when it sets an `EXIT` trap, prints `killed`, or sets its title after it changed `PATH` (#1552, #1553, #1581)
- A failed spy or snapshot assertion skips the assertions behind it, like any other (#1587)
- `read` can be mocked, and doubles of `docker-compose` and `docker_compose` no longer share their calls (#1555, #1577)
- `assert_less_than`, `assert_greater_than` and their `_or_equal_` forms compare decimals and reject text (#1473)

#### Reports and output

- TAP output is valid: one numbered line per test, also in parallel runs, with details that `prove` can read (#1570, #1576, #1581)
- `--output json`, `junit` and `tap` print only the document to stdout, and `--list` only the list (#1554, #1581)
- JUnit messages have the whole reason, and a byte that is not UTF-8 no longer breaks a report (#1570, #1577)
- The output of parallel tests no longer mixes, and messages on stderr appear once (#1575)
- Times are right on a Linux with BusyBox (#1573)

#### Coverage

- Functions are found in more spellings, such as `function build {` and `deploy-app() {`, and their first line no longer counts as missed (#1591)
- Quotes such as `$'it\'s'` and a `$( ... )` over several lines no longer shift the covered lines (#1571, #1582)

#### Command line

- `bashunit watch` follows every path you give, and goes on when an editor replaces a file or the file watcher fails (#1574, #1577)
- `path:line` runs only the test at that line, and links to folders work as paths (#1567, #1577)
- Named suites keep their paths next to options such as `--filter` (#1540)
- `--rerun-failed` keeps its list when two runs end at the same time (#1562)
- `--snapshot-prune` deletes nothing when no test file is selected (#1528)
- Report and coverage options refuse to overwrite a shell script (#1475)
- On Bash 3.0, `install.sh` stops when the download fails, and `--changed` names an unknown git ref (#1549)

### Security

- Each user gets a private temporary folder, `bashunit-<uid>`. You can delete the shared `bashunit` folder of older versions (#1471)
- `bashunit upgrade` verifies the checksum before it replaces the file, like `install.sh` (#1472)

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
