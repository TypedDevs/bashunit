import * as vscode from 'vscode'
import { findTests, titleOf } from './discover.ts'

export const TEST_FILES = '**/*[tT]est.{sh,bash}'
const NO_TEST_FILES = '**/node_modules/**'

/** Whether findAll would find a file that somebody edits. */
function isInWorkspace(file: vscode.Uri): boolean {
  return (
    vscode.workspace.getWorkspaceFolder(file) !== undefined &&
    !/(^|\/)node_modules\//.test(vscode.workspace.asRelativePath(file, false))
  )
}

/** The test files of the workspace and their functions, as items of the Test Explorer. */
export class TestTree {
  constructor(private readonly controller: vscode.TestController) {}

  async findAll(): Promise<void> {
    const files = await vscode.workspace.findFiles(TEST_FILES, NO_TEST_FILES)
    const known = new Set(files.map(String))
    this.controller.items.forEach((item) => {
      if (!known.has(item.id)) this.controller.items.delete(item.id)
    })
    await Promise.all(files.map((file) => this.read(file)))
  }

  /** Reads a file again, as it is on the disk. A file without tests has no item. */
  async read(file: vscode.Uri): Promise<vscode.TestItem | undefined> {
    let content: Uint8Array
    try {
      content = await vscode.workspace.fs.readFile(file)
    } catch {
      this.remove(file)
      return undefined
    }
    return this.update(file, Buffer.from(content).toString('utf8'))
  }

  update(file: vscode.Uri, source: string): vscode.TestItem | undefined {
    const tests = isInWorkspace(file) ? findTests(source) : []
    if (tests.length === 0) {
      this.remove(file)
      return undefined
    }
    const item = this.fileItem(file)
    item.children.replace(
      tests.map((test) => {
        const child = this.controller.createTestItem(test.name, test.title, file)
        child.range = new vscode.Range(test.line, 0, test.line, 0)
        child.tags = test.tags.map((tag) => new vscode.TestTag(tag))
        return child
      })
    )
    return item
  }

  remove(file: vscode.Uri): void {
    this.controller.items.delete(file.toString())
  }

  /** The item of a function, also of one that only exists while bashunit runs the file. */
  functionItem(file: vscode.TestItem, name: string): vscode.TestItem {
    const known = file.children.get(name)
    if (known) return known
    const item = this.controller.createTestItem(name, titleOf(name), file.uri)
    file.children.add(item)
    return item
  }

  private fileItem(file: vscode.Uri): vscode.TestItem {
    const known = this.controller.items.get(file.toString())
    if (known) return known
    const item = this.controller.createTestItem(file.toString(), vscode.workspace.asRelativePath(file), file)
    this.controller.items.add(item)
    return item
  }
}
