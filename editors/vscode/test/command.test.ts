import assert from 'node:assert/strict'
import { mkdirSync, mkdtempSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { test } from 'node:test'
import { commandArguments, findExecutable, pathIn } from '../src/command.ts'

test('selects files and lines', () => {
  const selections = [{ path: 'tests/a_test.sh' }, { path: 'tests/b_test.sh', lines: [3, 9] }]
  assert.deepEqual(commandArguments(selections, '/tmp/report.json', ['--parallel']), [
    'test',
    '--parallel',
    '--report-json',
    '/tmp/report.json',
    'tests/a_test.sh',
    'tests/b_test.sh:3',
    'tests/b_test.sh:9'
  ])
})

test('never starts bashunit without a path, which runs all tests of a project', () => {
  assert.throws(() => commandArguments([], '/tmp/report.json', []), /no test/)
  assert.throws(() => commandArguments([{ path: 'a_test.sh', lines: [] }], '/tmp/report.json', []), /no test/)
})

test('writes a path so that it is not an option', () => {
  assert.equal(pathIn('/project', '/project/tests/a_test.sh'), 'tests/a_test.sh')
  assert.equal(pathIn('/project', '/project/-a_test.sh'), './-a_test.sh')
})

test('finds the bashunit of the project', () => {
  const folder = mkdtempSync(join(tmpdir(), 'bashunit-'))
  assert.equal(findExecutable(folder, ''), 'bashunit')
  mkdirSync(join(folder, 'bashunit'))
  assert.equal(findExecutable(folder, ''), 'bashunit')
  mkdirSync(join(folder, 'lib'))
  writeFileSync(join(folder, 'lib/bashunit'), '')
  assert.equal(findExecutable(folder, ''), './lib/bashunit')
  assert.equal(findExecutable(folder, 'vendor/bashunit'), 'vendor/bashunit')
})
