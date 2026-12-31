import * as assert from 'node:assert/strict'
import { execFile } from 'node:child_process'
import { existsSync, mkdtempSync, readdirSync, readFileSync, rmSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import * as vscode from 'vscode'
import type { Api } from '../../src/extension.ts'
import { parseReport } from '../../src/report.ts'
import { Runner } from '../../src/runner.ts'

interface Outcome {
  state: 'passed' | 'failed' | 'errored' | 'skipped'
  messages: vscode.TestMessage[]
}

const NO_TOKEN = new vscode.CancellationTokenSource().token
let api: Api
/** What the last run printed. */
let output = ''

/** Runs items and records what the extension reports about each function and each file. */
async function outcomesOf(include: vscode.TestItem[] | undefined): Promise<Map<string, Outcome>> {
  const outcomes = new Map<string, Outcome>()
  type Reason = vscode.TestMessage | readonly vscode.TestMessage[] | number
  const record = (state: Outcome['state']) => (item: vscode.TestItem, reason?: Reason) => {
    const messages = [reason].flat().filter((entry) => entry instanceof vscode.TestMessage)
    outcomes.set(item.parent ? `${item.parent.label}::${item.id}` : item.label, { state, messages })
  }
  const createTestRun = api.controller.createTestRun
  output = ''
  api.controller.createTestRun = () => ({
    name: undefined,
    token: NO_TOKEN,
    isPersisted: false,
    onDidDispose: new vscode.EventEmitter<void>().event,
    enqueued() {},
    started() {},
    addCoverage() {},
    appendOutput(text) {
      output += text
    },
    end() {},
    passed: record('passed'),
    failed: record('failed'),
    errored: record('errored'),
    skipped: record('skipped')
  })
  try {
    await api.runner.run(new vscode.TestRunRequest(include), NO_TOKEN)
  } finally {
    api.controller.createTestRun = createTestRun
  }
  return outcomes
}

function outcomeOf(outcomes: Map<string, Outcome>, id: string): Outcome {
  const outcome = outcomes.get(id)
  assert.ok(outcome, `no outcome for ${id}`)
  return outcome
}

function workspaceUri(): vscode.Uri {
  const folder = vscode.workspace.workspaceFolders?.[0]
  assert.ok(folder, 'no workspace folder')
  return folder.uri
}

async function waitFor(condition: () => boolean): Promise<void> {
  while (!condition()) await new Promise((resolve) => setTimeout(resolve, 50))
}

function item(file: string, name?: string): vscode.TestItem {
  const files = [...api.controller.items].map(([, entry]) => entry)
  const found = files.find((entry) => entry.label === file)
  assert.ok(found, `no item for ${file}`)
  if (name === undefined) return found
  const child = found.children.get(name)
  assert.ok(child, `no item for ${name}`)
  return child
}

suite('The Test Explorer', () => {
  suiteSetup(async () => {
    const extension = vscode.extensions.getExtension<Api>('TypedDevs.bashunit')
    assert.ok(extension)
    api = await extension.activate()
    await api.tree.findAll()
  })

  test('lists the functions of the test files', () => {
    const names = [...item('tests/results_test.sh').children].map(([name]) => name)
    assert.deepEqual(names, [
      'test_passes',
      'test_values_differ',
      'test_texts_differ',
      'test_is_skipped',
      'test_math::adds',
      'test_with_rows',
      'test_has_a_shell_error'
    ])
  })

  test('has the same results as the command line', async () => {
    const outcomes = await outcomesOf([item('tests/results_test.sh')])

    const cwd = workspaceUri().fsPath
    const bashunit = join(cwd, vscode.workspace.getConfiguration('bashunit').get('path', ''))
    const report = await new Promise<string>((resolve) => {
      execFile(bashunit, ['--output', 'json', 'tests/results_test.sh'], { cwd }, (_, output) => resolve(output))
    })
    const expected = new Map<string, string>()
    for (const row of parseReport(report).rows) {
      assert.ok(row.id, `no id for ${row.name}`)
      const id = row.id.replace('test_math%3A%3Aadds', 'test_math::adds')
      if (expected.get(id) !== 'failed') expected.set(id, row.status)
    }
    assert.equal(expected.size, 7)
    assert.deepEqual(new Map([...outcomes].map(([id, { state }]) => [id, state])), expected)
  })

  test('shows both values of a comparison at the line of the failure', async () => {
    const outcomes = await outcomesOf([item('tests/results_test.sh')])

    const [message] = outcomeOf(outcomes, 'tests/results_test.sh::test_values_differ').messages
    assert.equal(message.expectedOutput, 'expected value')
    assert.equal(message.actualOutput, 'actual value')
    assert.equal(message.location?.range.start.line, 7)
    assert.equal(message.message, "Expected 'expected value' but got 'actual value'")
    const [text] = outcomeOf(outcomes, 'tests/results_test.sh::test_texts_differ').messages
    assert.equal(text.expectedOutput, 'one\ntwo\nthree')
    assert.equal(text.actualOutput, 'one\n2\nthree')
    const [error] = outcomeOf(outcomes, 'tests/results_test.sh::test_has_a_shell_error').messages
    assert.match(String(error.message), /no_such_command_of_the_extension: command not found/)
  })

  test('runs only the functions that you choose', async () => {
    const outcomes = await outcomesOf([
      item('tests/results_test.sh', 'test_passes'),
      item('tests/results_test.sh', 'test_with_rows')
    ])

    assert.deepEqual(
      [...outcomes.keys()],
      ['tests/results_test.sh::test_passes', 'tests/results_test.sh::test_with_rows']
    )
    const [row, ...others] = outcomeOf(outcomes, 'tests/results_test.sh::test_with_rows').messages
    assert.equal(row.message, "('3') Expected '2' but got '3'")
    assert.equal(others.length, 0)
  })

  test('gives each test behind a failed hook its reason', async () => {
    const outcomes = await outcomesOf([item('tests/hook_test.sh')])

    const outcome = outcomeOf(outcomes, 'tests/hook_test.sh::test_behind_a_failed_hook')
    assert.equal(outcome.state, 'errored')
    assert.match(String(outcome.messages[0].message), /no database/)
  })

  test('shows a failed teardown at the file, when its tests passed', async () => {
    const outcomes = await outcomesOf([item('tests/teardown_test.sh')])

    assert.equal(outcomeOf(outcomes, 'tests/teardown_test.sh::test_before_the_teardown').state, 'passed')
    const outcome = outcomeOf(outcomes, 'tests/teardown_test.sh')
    assert.equal(outcome.state, 'errored')
    assert.match(String(outcome.messages[0].message), /tear_down_after_script/)
  })

  test('skips a function that the file defines on another system only', async () => {
    const outcomes = await outcomesOf([item('tests/system_test.sh')])

    assert.equal(outcomeOf(outcomes, 'tests/system_test.sh::test_on_every_system').state, 'passed')
    assert.equal(outcomeOf(outcomes, 'tests/system_test.sh::test_on_another_system').state, 'skipped')
  })

  test('runs nothing for a test that is not saved yet', async () => {
    const file = item('tests/teardown_test.sh')
    assert.ok(file.uri)
    api.tree.update(file.uri, 'function test_new() { assert_same 1 1; }')

    const outcomes = await outcomesOf([item('tests/teardown_test.sh', 'test_new')])

    assert.deepEqual([...outcomes.keys()], ['tests/teardown_test.sh::test_new'])
    const outcome = outcomeOf(outcomes, 'tests/teardown_test.sh::test_new')
    assert.equal(outcome.state, 'errored')
    assert.match(String(outcome.messages[0].message), /Save the file/)
  })

  test('says in the output how to get bashunit when it is missing', async () => {
    const settings = vscode.workspace.getConfiguration('bashunit')
    const path = settings.get('path')
    await settings.update('path', 'no/such/bashunit')
    try {
      const outcomes = await outcomesOf([item('tests/results_test.sh', 'test_passes')])

      assert.equal(outcomeOf(outcomes, 'tests/results_test.sh::test_passes').state, 'errored')
      assert.match(output, /^Cannot find '.*no\/such\/bashunit'\. Install bashunit \(https:/)
    } finally {
      await settings.update('path', path)
    }
  })

  test('lists no file outside of the workspace', () => {
    const size = api.controller.items.size
    api.tree.update(vscode.Uri.file('/tmp/outside_test.sh'), 'function test_a() { :; }')
    const inPackage = vscode.Uri.joinPath(workspaceUri(), 'node_modules/a/a_test.sh')
    api.tree.update(inPackage, 'function test_a() { :; }')
    assert.equal(api.controller.items.size, size)
  })

  test('ends the tests when the editor closes', async () => {
    const folder = mkdtempSync(join(tmpdir(), 'slow-'))
    process.env.SLOW_TEST_FOLDER = folder
    const reports = () => readdirSync(tmpdir()).filter((name) => name.startsWith('bashunit-vscode-'))
    const before = reports()
    const runner = new Runner(api.controller, api.tree)
    const run = runner.run(new vscode.TestRunRequest([item('tests/slow_test.sh')]), NO_TOKEN)
    const pidFile = join(folder, 'pid')
    await waitFor(() => existsSync(pidFile) && readFileSync(pidFile, 'utf8') !== '')

    const start = Date.now()
    await runner.close()
    await run

    assert.ok(Date.now() - start < 4000)
    const pid = Number(readFileSync(pidFile, 'utf8'))
    // A process that got a signal still has its number for a moment.
    await waitFor(() => {
      try {
        return !process.kill(pid, 0)
      } catch {
        return true
      }
    })
    assert.ok(existsSync(join(folder, 'teardown')))
    assert.deepEqual(reports(), before)
    rmSync(folder, { recursive: true })
  })
})
