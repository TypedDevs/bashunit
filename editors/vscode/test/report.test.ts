import assert from 'node:assert/strict'
import { test } from 'node:test'
import { failuresByFile, functionIn, parseReport, resultsById } from '../src/report.ts'

const row = (fields: object): object => ({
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
const report = (...tests: object[]): string => JSON.stringify({ outcome: 'passed', summary: {}, tests })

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
  assert.throws(() => parseReport('{"summary": {}, "tests": []}'), /needs a bashunit after version 0\.53\.0/)
  assert.throws(() => parseReport('[]'), /The report is no object/)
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
