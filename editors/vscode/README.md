# bashunit for Visual Studio Code

Run your [bashunit](https://bashunit.com) tests from the editor. bashunit is a testing library for Bash scripts.

![The Test Explorer beside a failed test, which shows the expected and the actual value](images/test-explorer.png)

- The Test Explorer lists the `test_` functions of your test files.
- The icon beside a test runs it. You can also run a file, or all tests.
- A failed test shows its message at the line where it failed. When two values differ, you see both side by side.
- With "Turn on Continuous Run", the tests run again each time you save a shell file.

## What you need

- bashunit 0.54.0 or newer, see [Installation](https://bashunit.com/installation). The extension uses `lib/bashunit`, `bashunit` or `node_modules/.bin/bashunit` of your project, or else the one in your `PATH`.
- macOS or Linux. On Windows, open your project [in WSL](https://code.visualstudio.com/docs/remote/wsl).
- Test files that end in `test.sh` or `test.bash`, also with a capital T.

## Settings

| Setting | Meaning |
|---|---|
| `bashunit.path` | The `bashunit` to run, when it is in another place. |
| `bashunit.arguments` | [Options](https://bashunit.com/command-line) for each run, for example `["--parallel"]`. |

bashunit starts in the folder that you opened, so it also reads the settings in `.env` and `.bashunitrc` there.

## Build it yourself

In a copy of the [repository](https://github.com/TypedDevs/bashunit), with Node.js 22:

```bash
cd editors/vscode
npm ci
npm run package
code --install-extension bashunit-*.vsix
```

`npm test` runs the unit tests, and `npm run test:editor` the tests in a real editor.

## Questions and problems

Write an [issue](https://github.com/TypedDevs/bashunit/issues), and add the output of the Test Results panel.
