import assert from 'node:assert/strict'
import { test } from 'node:test'
import {
  failuresByFile,
  failuresOf,
  functionIn,
  parseReport,
  resultsById,
  type Failure
} from '../src/report.ts'

/** A test as bashunit writes it. */
interface WrittenRow {
  id?: string
  file: string
  name: string
  status: string
  duration_ms: number
  retries: number
  message: string
  failure_location: { file: string; line: number } | null
  expected?: string
  actual?: string
}

const row = (fields: Partial<WrittenRow>): WrittenRow => ({
  id: 'tests/a_test.sh::test_a',
  file: 'tests/a_test.sh',
  name: 'A',
  status: 'passed',
  duration_ms: 5,
  retries: 0,
  message: '',
  failure_location: null,
  ...fields
})
const report = (...tests: Partial<WrittenRow>[]): string => JSON.stringify({ outcome: 'passed', summary: {}, tests })

test('reads the rows of a report', () => {
  const failure = {
    status: 'failed',
    message: "Expected 'a' but got 'b'",
    failure_location: { file: 'tests/a_test.sh', line: 12 },
    expected: 'a',
    actual: 'b'
  }
  assert.deepEqual(parseReport(report(row(failure))).rows, [
    {
      id: 'tests/a_test.sh::test_a',
      file: 'tests/a_test.sh',
      name: 'A',
      status: 'failed',
      duration: 5,
      message: "Expected 'a' but got 'b'",
      line: 12,
      expected: 'a',
      actual: 'b'
    }
  ])
})

test('names what is wrong with a report', () => {
  const old = '{"summary": {}, "tests": []}'
  assert.throws(() => parseReport(old), /needs bashunit 0\.54\.0 or newer, see https:.*#updating/)
  assert.throws(() => parseReport('[]'), /The report is no object/)
  assert.throws(() => parseReport('{"outcome": "passed"}'), /no list of tests/)
  assert.throws(() => parseReport(report(row({ status: 'lost' }))), /unknown status 'lost'/)
  assert.throws(() => parseReport(report({ status: 'passed' })), /no file or name/)
})

test('puts the rows of a data provider together', () => {
  const { rows } = parseReport(report(row({}), row({ status: 'failed', message: 'no' }), row({ status: 'skipped' })))
  const result = resultsById(rows).get('tests/a_test.sh::test_a')
  assert.equal(result?.state, 'failed')
  assert.equal(result?.duration, 15)
  assert.deepEqual(result?.failures.map(({ message }) => message), ['no'])
})

test('a function is skipped only when all of its rows are', () => {
  const state = (...statuses: string[]): string | undefined => {
    const { rows } = parseReport(report(...statuses.map((status) => row({ status }))))
    return resultsById(rows).get('tests/a_test.sh::test_a')?.state
  }
  assert.equal(state('skipped', 'incomplete'), 'skipped')
  assert.equal(state('skipped', 'passed'), 'passed')
  assert.equal(state('risky', 'skipped'), 'passed')
  assert.equal(state('flaky'), 'passed')
})

test('a failure outside of the tests belongs to the file', () => {
  const { rows } = parseReport(report(row({ id: undefined, name: 'Set up before script', status: 'failed' }), row({})))
  assert.deepEqual([...failuresByFile(rows).keys()], ['tests/a_test.sh'])
  assert.equal(resultsById(rows).size, 1)
})

test('reads the name of the function in an id', () => {
  assert.equal(functionIn('tests/a_test.sh::test_math%3A%3Aadds_100%25', 'tests/a_test.sh'), 'test_math::adds_100%')
  assert.equal(functionIn('tests/a_test.sh::test_100%253A', 'tests/a_test.sh'), 'test_100%3A')
  assert.equal(functionIn('tests/a_test.sh::test_a', 'a_test.sh'), undefined)
})

/** What went wrong in a test that the tree calls "A". */
const failures = (message: string[], fields: Partial<WrittenRow> = {}): Failure[] => {
  const location = { file: 'tests/a_test.sh', line: 12 }
  const failed = row({ status: 'failed', message: message.join('\n'), failure_location: location, ...fields })
  return failuresOf(parseReport(report(failed)).rows[0], 'A')
}
const textOf = (message: string[], fields?: Partial<WrittenRow>): string => failures(message, fields)[0].text

test('the first line of a failure says what went wrong', () => {
  const heading = '✗ Failed: A'
  const place = '    at tests/a_test.sh:12'
  assert.equal(textOf([heading, "    Expected 'ab'", "    to contain 'c'", place]), "Expected 'ab' to contain 'c'")
  assert.equal(textOf([heading, "    Expected 'a'", "    but got  'b'", place]), "Expected 'a' but got 'b'")
  assert.equal(textOf([heading, "    Expected 'a'", '    to be empty', place]), "Expected 'a' to be empty")
  assert.equal(textOf([heading, "    Message: 'It's late'", place]), "It's late")
  assert.equal(textOf(['a: command not found (tests/a_test.sh:12)']), 'a: command not found')
  assert.equal(textOf(['']), 'The test failed.')
  assert.equal(textOf([heading]), 'The test failed.')
  assert.equal(textOf([heading, '    Message:', '      ', '      Second line']), 'Second line')
  const [first] = textOf([heading, '    Expected', '      ', '      b', '    to be empty']).split('\n')
  assert.equal(first, "Expected 'b…' to be empty")
})

test('the lines below it have what the first line leaves out', () => {
  assert.equal(
    textOf(['✗ Failed: A', '    Expected', '      a', '      ', '      b', "    to contain 'c'"]),
    ["Expected 'a…' to contain 'c'", '', 'Expected', '  a', '  ', '  b', "to contain 'c'"].join('\n')
  )
  assert.equal(
    textOf(['✗ Failed: A', "    Expected 'a'", '    to contain', '      b', '      c']),
    ["Expected 'a' to contain 'b…'", '', "Expected 'a'", 'to contain', '  b', '  c'].join('\n')
  )
  assert.equal(
    textOf(['✗ Failed: A', "    Expected 'a…'", "    but got  'a…'", '      a', '    [-b-]{+c+}']),
    ["Expected 'a…' but got 'a…'", '  a', '[-b-]{+c+}'].join('\n')
  )
  assert.equal(textOf(['✗ Failed: A', '    Message:', '      One:', '        two']), 'One:\n  two')
  assert.equal(
    textOf(['✗ Failed: A', "    Expected 'a'", "    but got  'b'", '    at b.sh:3', '    in check at b.sh:9']),
    ["Expected 'a' but got 'b'", 'at b.sh:3', 'in check at b.sh:9'].join('\n')
  )
  assert.equal(
    textOf(['✗ Failed: A', '    Expected to match the snapshot', '    Snapshot: a.snapshot', '    one']),
    ['Expected to match the snapshot', 'Snapshot: a.snapshot', 'one'].join('\n')
  )
})

test('a failure has a name only when the tree shows another one', () => {
  const lines = ["    Expected 'a'", '    to be empty']
  assert.equal(textOf(["✗ Failed: A ('a', 'b')", ...lines]), "('a', 'b') Expected 'a' to be empty")
  assert.equal(textOf(['✗ Failed: The port', ...lines]), "The port: Expected 'a' to be empty")
  assert.equal(textOf(['✗ Failed: The port:', ...lines]), "The port: Expected 'a' to be empty")
  assert.equal(textOf(['✗ Failed: The', 'port', ...lines]), "The port: Expected 'a' to be empty")
  assert.equal(textOf(['no database'], { name: 'Set up' }), 'Set up: no database')
  assert.equal(textOf(['no database'], { name: "A ('a')" }), "('a') no database")
})

test('each failure of a test has its own line', () => {
  const values = { expected: '1', actual: '2' }
  const all = (message: string[]) =>
    failures(message, values).map(({ text, line, expected, actual }) => [text, line, expected, actual])
  const compared = ['✗ Failed: A', "    Expected '1'", "    but got  '2'", '    at tests/a_test.sh:4']
  const labelled = ['✗ Failed: The port', "    Expected 'x'", '    to be empty', '    at tests/a_test.sh:6']
  assert.deepEqual(all([...compared, ...labelled]), [
    ["Expected '1' but got '2'", 4, '1', '2'],
    ["The port: Expected 'x' to be empty", 6, undefined, undefined]
  ])
  assert.deepEqual(all(['a: not found (tests/a_test.sh:5)', ...compared]), [
    ['a: not found', 5, undefined, undefined],
    ["Expected '1' but got '2'", 4, '1', '2']
  ])
  // The line of the report is then that of the assertion.
  const [elsewhere] = all(['a: not found (lib.sh:5)', ...compared])
  assert.deepEqual(elsewhere, ['a: not found (lib.sh:5)', undefined, undefined, undefined])
})

test('version 0.54.0 has the text of an error only, and the values of the assertion before it', () => {
  const all = (message: string, values: Partial<WrittenRow>) =>
    failures([message], values).map(({ text, line, expected, actual }) => [text, line, expected, actual])
  assert.deepEqual(all('a: not found (tests/a_test.sh:12)', { expected: '1', actual: '2\n3' }), [
    ['a: not found', 12, undefined, undefined],
    ["Expected '1' but got '2…'", undefined, '1', '2\n3']
  ])
  // The line of the report is that of the assertion when the error is in another file.
  assert.deepEqual(all('a: not found (lib.sh:3)', { expected: '1', actual: '2' }), [
    ['a: not found (lib.sh:3)', undefined, undefined, undefined],
    ["Expected '1' but got '2'", 12, '1', '2']
  ])
  assert.equal(all('a: not found (tests/a_test.sh:12)', {}).length, 1)
})

test('the place of a failure is the last one in its text, or else that of the report', () => {
  const compared = ['✗ Failed: A', "    Expected 'a…'", "    but got  'a…'", '    at tests/a_test.sh:3']
  const [failure] = failures([...compared, '    [-b-]{+c+}', '    at tests/a_test.sh:7'])
  assert.deepEqual([failure.line, failure.text.split('\n')[1]], [7, 'at tests/a_test.sh:3'])
  assert.equal(failures(['✗ Failed: A', '    Expected to match the snapshot'])[0].line, 12)
})
