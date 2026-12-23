import { mkdtempSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { defineConfig } from '@vscode/test-cli'

export default defineConfig({
  files: 'out/*.test.js',
  version: process.env.VSCODE_VERSION || 'stable',
  workspaceFolder: 'test/workspace',
  // The path of a socket in there has at most 103 characters, so not in the project.
  launchArgs: ['--user-data-dir', mkdtempSync(join(tmpdir(), 'vscode-')), '--disable-extensions'],
  mocha: { ui: 'tdd', timeout: 60_000 }
})
