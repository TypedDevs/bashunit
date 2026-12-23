import * as vscode from 'vscode'
import { onceMore } from './queue.ts'
import { Runner } from './runner.ts'
import { TEST_FILES, TestTree } from './tree.ts'

/** What the tests of the extension use. */
export interface Api {
  controller: vscode.TestController
  tree: TestTree
  runner: Runner
}

let active: Runner | undefined

/** The editor closes or loads the window again. */
export function deactivate(): Promise<void> | undefined {
  return active?.close()
}

export function activate(context: vscode.ExtensionContext): Api {
  const controller = vscode.tests.createTestController('bashunit', 'bashunit')
  const tree = new TestTree(controller)
  const runner = new Runner(controller, tree)
  active = runner

  controller.resolveHandler = async (item) => {
    if (!item) await tree.findAll()
    else if (item.uri) await tree.read(item.uri)
  }
  controller.refreshHandler = () => tree.findAll()
  controller.createRunProfile(
    'Run',
    vscode.TestRunProfileKind.Run,
    (request, token) => (request.continuous ? runOnSave(runner, request, token) : runner.run(request, token)),
    true,
    undefined,
    true
  )

  const watcher = vscode.workspace.createFileSystemWatcher(TEST_FILES)
  watcher.onDidCreate((file) => tree.read(file))
  watcher.onDidChange((file) => tree.read(file))
  watcher.onDidDelete((file) => tree.remove(file))
  const selector = { scheme: 'file', pattern: TEST_FILES }
  context.subscriptions.push(
    controller,
    watcher,
    vscode.workspace.onDidChangeWorkspaceFolders(() => tree.findAll()),
    vscode.workspace.onDidChangeTextDocument(({ document }) => {
      if (vscode.languages.match(selector, document)) tree.update(document.uri, document.getText())
    })
  )
  return { controller, tree, runner }
}

/** Runs the tests now, and again each time a shell file is saved. */
async function runOnSave(
  runner: Runner,
  request: vscode.TestRunRequest,
  token: vscode.CancellationToken
): Promise<void> {
  const run = onceMore(async () => {
    if (!token.isCancellationRequested) await runner.run(request, token)
  })
  const listener = vscode.workspace.onDidSaveTextDocument((document) => {
    if (document.languageId === 'shellscript') void run()
  })
  token.onCancellationRequested(() => listener.dispose())
  await run()
}
