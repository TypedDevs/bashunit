import { mkdtemp, readFile, rm } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { stripVTControlCharacters } from 'node:util'
import * as vscode from 'vscode'
import { commandArguments, findExecutable, pathIn, type Selection } from './command.ts'
import { startBashunit, type Finished } from './process.ts'
import { failuresByFile, functionIn, parseReport, resultsById, type Report, type Row } from './report.ts'
import type { TestTree } from './tree.ts'

const HOW_TO_INSTALL =
  'Install bashunit (https://bashunit.com/installation), or set its path in "bashunit.path".'
const NOT_ON_DISK = 'This test is not in the file on the disk. Save the file, or run the whole file.'

const SECONDS_TO_STOP = 5
/** The editor waits 4 seconds for its extensions when it closes. */
const SECONDS_TO_CLOSE = 3

/** The tests to run in one file: all of them, or these functions. */
interface FileTests {
  item: vscode.TestItem
  only?: Map<string, vscode.TestItem>
}

export class Runner {
  private readonly closing = new vscode.CancellationTokenSource()
  private readonly active = new Set<Promise<void>>()

  constructor(
    private readonly controller: vscode.TestController,
    private readonly tree: TestTree
  ) {}

  run(request: vscode.TestRunRequest, token: vscode.CancellationToken): Promise<void> {
    const active = this.runAll(request, token).finally(() => this.active.delete(active))
    this.active.add(active)
    return active
  }

  /** Ends all runs, because the editor closes. */
  async close(): Promise<void> {
    this.closing.cancel()
    await Promise.allSettled(this.active)
  }

  private async runAll(request: vscode.TestRunRequest, token: vscode.CancellationToken): Promise<void> {
    const run = this.controller.createTestRun(request)
    try {
      for (const [folder, files] of await this.filesByFolder(run, request)) {
        if (this.isStopped(token)) break
        await this.runFolder(run, folder, files, token)
      }
    } finally {
      run.end()
    }
  }

  private isStopped(token: vscode.CancellationToken): boolean {
    return token.isCancellationRequested || this.closing.token.isCancellationRequested
  }

  private async filesByFolder(
    run: vscode.TestRun,
    request: vscode.TestRunRequest
  ): Promise<Map<vscode.WorkspaceFolder, FileTests[]>> {
    const wanted = new Map<string, FileTests>()
    const included = request.include ?? [...this.controller.items].map(([, item]) => item)
    for (const item of included) {
      const file = item.parent ?? item
      const entry = wanted.get(file.id)
      if (!item.parent) wanted.set(file.id, { item: file })
      else if (!entry) wanted.set(file.id, { item: file, only: new Map([[item.id, item]]) })
      else entry.only?.set(item.id, item)
    }

    const folders = new Map<vscode.WorkspaceFolder, FileTests[]>()
    for (const { item, only } of wanted.values()) {
      const folder = item.uri && vscode.workspace.getWorkspaceFolder(item.uri)
      if (!item.uri || !folder) continue
      // The lines select the tests, so they have to be those on the disk.
      const file = await this.tree.read(item.uri)
      const missing = only ? [...only.values()].filter(({ id }) => !file?.children.get(id)) : file ? [] : [item]
      failAll(run, missing, NOT_ON_DISK)
      if (!file) continue
      const tests = withoutExcluded({ item: file, only }, request.exclude ?? [])
      if (tests) folders.set(folder, [...(folders.get(folder) ?? []), tests])
    }
    return folders
  }

  private async runFolder(
    run: vscode.TestRun,
    folder: vscode.WorkspaceFolder,
    files: FileTests[],
    token: vscode.CancellationToken
  ): Promise<void> {
    const root = folder.uri.fsPath
    const items = files.flatMap(itemsOf)
    if (items.length === 0) return
    for (const item of items) run.started(item)

    const settings = vscode.workspace.getConfiguration('bashunit', folder)
    const executable = findExecutable(root, settings.get('path', ''))
    const extra = settings.get<string[]>('arguments', [])
    const reportFolder = await mkdtemp(join(tmpdir(), 'bashunit-vscode-'))
    const reportPath = join(reportFolder, 'report.json')
    try {
      const args = commandArguments(files.map((tests) => selectionOf(root, tests)), reportPath, extra)
      const bashunit = startBashunit(executable, args, root, (text) =>
        run.appendOutput(text.replace(/\r?\n/g, '\r\n'))
      )
      const listeners = vscode.Disposable.from(
        token.onCancellationRequested(() => bashunit.stop(SECONDS_TO_STOP)),
        this.closing.token.onCancellationRequested(() => bashunit.stop(SECONDS_TO_CLOSE))
      )
      const finished = await bashunit.finished.finally(() => listeners.dispose())
      if (this.isStopped(token)) return
      const report = await readFile(reportPath, 'utf8').catch(() => undefined)
      if (report === undefined) failAll(run, items, reasonOf(finished))
      else this.showReport(run, root, files, parseReport(report))
    } catch (error) {
      const reason = error instanceof Error ? error.message : String(error)
      failAll(run, items, isMissing(error) ? `Cannot find '${executable}'. ${HOW_TO_INSTALL}` : reason)
    } finally {
      await rm(reportFolder, { recursive: true, force: true })
    }
  }

  private showReport(run: vscode.TestRun, root: string, files: FileTests[], report: Report): void {
    const results = resultsById(report.rows)
    const failures = failuresByFile(report.rows)
    const titles = new Map(report.rows.map((row) => [row.id, row.name]))
    for (const tests of files) {
      const path = pathOf(root, tests.item)
      const missing = new Set(itemsOf(tests))
      for (const [id, result] of results) {
        const name = functionIn(id, path)
        if (name === undefined) continue
        const item = this.tree.functionItem(tests.item, name, titles.get(id) ?? name)
        missing.delete(item)
        if (result.state === 'skipped') run.skipped(item)
        else if (result.state === 'passed') run.passed(item, result.duration)
        else run.failed(item, result.failures.map((row) => messageOf(row, item)), result.duration)
      }
      const reasons = (failures.get(path) ?? []).map((row) => messageOf(row, tests.item))
      if (reasons.length > 0) {
        // A set_up_before_script that fails leaves tests without a result, a tear_down_after_script does not.
        for (const item of missing.size > 0 ? missing : [tests.item]) run.errored(item, reasons)
      } else if (report.rows.length > 0) {
        // The file defines them on another system only.
        for (const item of missing) run.skipped(item)
      } else {
        failAll(run, [...missing], 'bashunit did not find this test when it ran the file.')
      }
    }
  }
}

/** Why bashunit wrote no report, for example because an option is wrong. */
function reasonOf({ exitCode, stderr }: Finished): string {
  return stripVTControlCharacters(stderr).trim() || `bashunit ended with exit code ${exitCode} and no report.`
}

function withoutExcluded(tests: FileTests, excluded: readonly vscode.TestItem[]): FileTests | undefined {
  if (excluded.some((item) => item.id === tests.item.id)) return undefined
  const names = new Set(
    excluded.filter((item) => item.parent?.id === tests.item.id).map((item) => item.id)
  )
  if (names.size === 0) return tests
  const only = new Map(itemsOf(tests).filter(({ id }) => !names.has(id)).map((item) => [item.id, item]))
  return only.size === 0 ? undefined : { item: tests.item, only }
}

function itemsOf({ item, only }: FileTests): vscode.TestItem[] {
  return [...item.children].map(([, child]) => child).filter((child) => !only || only.has(child.id))
}

function selectionOf(root: string, tests: FileTests): Selection {
  const path = pathOf(root, tests.item)
  if (!tests.only) return { path }
  return { path, lines: itemsOf(tests).map((item) => (item.range?.start.line ?? 0) + 1) }
}

function pathOf(root: string, file: vscode.TestItem): string {
  return pathIn(root, file.uri?.fsPath ?? '')
}

function messageOf(row: Row, item: vscode.TestItem): vscode.TestMessage {
  const message = row.expected !== undefined && row.actual !== undefined
    ? vscode.TestMessage.diff(row.message, row.expected, row.actual)
    : new vscode.TestMessage(row.message || 'The test failed.')
  const position = row.line === undefined ? item.range?.start : new vscode.Position(row.line - 1, 0)
  if (item.uri && position) message.location = new vscode.Location(item.uri, position)
  return message
}

function failAll(run: vscode.TestRun, items: vscode.TestItem[], reason: string): void {
  const message = new vscode.TestMessage(reason)
  for (const item of items) run.errored(item, message)
}

function isMissing(error: unknown): boolean {
  return error instanceof Error && 'code' in error && error.code === 'ENOENT'
}
