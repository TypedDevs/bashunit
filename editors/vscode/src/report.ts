export type Status = 'passed' | 'failed' | 'skipped' | 'incomplete' | 'flaky' | 'snapshot' | 'risky'

/** One row of the JSON report. A test with a data provider has a row for each set of values. */
export interface Row {
  /** `path::function`. A failure outside of the tests, as in a hook of the file, has none. */
  id?: string
  file: string
  name: string
  status: Status
  duration: number
  message: string
  /** 1-based line of the failure in the test file, if known. */
  line?: number
  /** Both values of a failed comparison. */
  expected?: string
  actual?: string
}

export interface Report {
  outcome: string
  rows: Row[]
}

const STATUSES: readonly string[] = ['passed', 'failed', 'skipped', 'incomplete', 'flaky', 'snapshot', 'risky']

/** Reads the report of `--report-json`. Throws when the text is no such report. */
export function parseReport(text: string): Report {
  const document = record(JSON.parse(text), 'The report')
  const tests = document.tests ?? []
  // Version 0.53.0 and older do not write it.
  if (typeof document.outcome !== 'string') {
    throw new Error('The extension needs bashunit 0.54.0 or newer, see https://bashunit.com/installation#updating.')
  }
  if (!Array.isArray(tests)) throw new Error('The report has no list of tests.')
  return { outcome: document.outcome, rows: tests.map(parseRow) }
}

function parseRow(value: unknown): Row {
  const row = record(value, 'A test of the report')
  const { id, file, name, status } = row
  if (typeof file !== 'string' || typeof name !== 'string') {
    throw new Error('A test of the report has no file or name.')
  }
  if (typeof status !== 'string' || !STATUSES.includes(status)) {
    throw new Error(`The report has a test with the unknown status '${String(status)}'.`)
  }
  const location = row.failure_location === null || row.failure_location === undefined
    ? {}
    : record(row.failure_location, 'The place of a failure')
  return {
    id: optionalText(id),
    file,
    name,
    status: status as Status,
    duration: typeof row.duration_ms === 'number' ? row.duration_ms : 0,
    message: optionalText(row.message) ?? '',
    line: typeof location.line === 'number' ? location.line : undefined,
    expected: optionalText(row.expected),
    actual: optionalText(row.actual)
  }
}

function record(value: unknown, what: string): Record<string, unknown> {
  if (typeof value !== 'object' || value === null || Array.isArray(value)) {
    throw new Error(`${what} is no object.`)
  }
  return value as Record<string, unknown>
}

function optionalText(value: unknown): string | undefined {
  return typeof value === 'string' ? value : undefined
}

/** The function in `path::function`, where a colon is %3A and a percent sign %25. */
export function functionIn(id: string, path: string): string | undefined {
  if (!id.startsWith(`${path}::`)) return undefined
  return id.slice(path.length + 2).replaceAll('%3A', ':').replaceAll('%25', '%')
}

/** The result of a function: that of its rows together. */
export interface Result {
  state: 'passed' | 'failed' | 'skipped'
  duration: number
  failures: Row[]
}

/** Puts the rows of each function together, under the id of the function. */
export function resultsById(rows: Row[]): Map<string, Result> {
  const results = new Map<string, Result>()
  for (const row of rows) {
    if (row.id === undefined) continue
    const result = results.get(row.id) ?? { state: 'skipped', duration: 0, failures: [] }
    result.duration += row.duration
    if (row.status === 'failed') {
      result.failures.push(row)
      result.state = 'failed'
    } else if (result.state === 'skipped' && row.status !== 'skipped' && row.status !== 'incomplete') {
      result.state = 'passed'
    }
    results.set(row.id, result)
  }
  return results
}

/** The failures of each file that belong to none of its tests. */
export function failuresByFile(rows: Row[]): Map<string, Row[]> {
  const failures = new Map<string, Row[]>()
  for (const row of rows) {
    if (row.id === undefined && row.status === 'failed') {
      failures.set(row.file, [...(failures.get(row.file) ?? []), row])
    }
  }
  return failures
}

/** One thing that went wrong in a test. */
export interface Failure {
  /** The editor shows only the first line beside the code, so that one says what went wrong. */
  text: string
  /** 1-based line in the test file, if known. */
  line?: number
  /** Both values of a failed comparison. */
  expected?: string
  actual?: string
}

const HEADING = /^✗ (?:Failed|Error): /

/** The error and the failed assertions of a row. The title is the name of the test in the tree. */
export function failuresOf(row: Row, title: string): Failure[] {
  const blocks = row.message.split(/\n(?=✗ (?:Failed|Error): )/)
  const compared = blocks.findIndex((block) => HEADING.test(block))
  const failures = blocks.map((block, index) => {
    if (!HEADING.test(block)) {
      const { text, line } = takePlace(block, ` (${row.file}:`, ')')
      return { text: nameBeside(row.name, title) + (text || 'The test failed.'), line }
    }
    const { text, line = row.line } = takePlace(block, `\n    at ${row.file}:`, '')
    // A name can have several lines, and the others are indented.
    const [heading] = text.split(/\n {4}/, 1)
    const details = text.split('\n').slice(heading.split('\n').length)
    const name = nameBeside(heading.replace(HEADING, '').replaceAll('\n', ' '), title)
    const failure = { text: name + withSummary(details).join('\n'), line }
    return index === compared ? { ...failure, expected: row.expected, actual: row.actual } : failure
  })
  const { expected, actual } = row
  if (compared < 0 && expected !== undefined && actual !== undefined) {
    // Version 0.54.0 leaves out the text of an assertion that failed next to the error.
    const text = `Expected ${quoted(expected)} but got ${quoted(actual)}`
    // Without a line of the error, the one of the report belongs to the assertion.
    failures.push({ text, line: failures[0].line === undefined ? row.line : undefined, expected, actual })
  }
  return failures
}

/** The first line of a value. */
function quoted(value: string): string {
  const [first, ...others] = value.split('\n')
  return `'${first}${others.length > 0 ? '…' : ''}'`
}

/** Cuts `<start><number><end>` out of a text, because the editor shows the place itself. */
function takePlace(text: string, start: string, end: string): { text: string; line?: number } {
  const from = text.lastIndexOf(start)
  const number = /^\d+/.exec(text.slice(from + start.length))?.[0]
  if (from < 0 || !number) return { text }
  const rest = text.slice(from + start.length + number.length)
  if (!rest.startsWith(end)) return { text }
  return { text: text.slice(0, from) + rest.slice(end.length), line: Number(number) }
}

/** What a name says beyond the title: the values of a data provider, or that it is another one. */
function nameBeside(name: string, title: string): string {
  if (name === title) return ''
  return name.startsWith(`${title} (`) ? `${name.slice(title.length + 1)} ` : `${name.replace(/:$/, '')}: `
}

/** Joins `Expected 'a'` and `to contain 'b'`. A value with several lines stands below its label. */
function withSummary(indented: string[]): string[] {
  const details = indented.map((line) => line.replace(/^ {4}/, ''))
  if (details.length === 0) return ['The test failed.']
  // Blank lines at the start would leave nothing for the label.
  if (details[0] === 'Message:') {
    return details.slice(1).map((line) => line.replace(/^ {2}/, '')).join('\n').trimStart().split('\n')
  }
  const message = /^Message: '(.*)'$/.exec(details[0])
  if (message) return [message[1], ...details.slice(1)]

  const parts: string[] = []
  let next = 0
  do {
    const label = details[next++]
    const start = next
    while (!label.endsWith("'") && details[next]?.startsWith('  ')) next++
    const [value] = details.slice(start, next).join('\n').trimStart().split('\n')
    parts.push(next > start ? `${label} '${value}…'` : label.replace(/ +'/, " '"))
  } while (parts.length < 2 && parts[0].startsWith("Expected '") && next < details.length)
  const isWhole = next === parts.length
  return [parts.join(' '), ...(isWhole ? details.slice(next) : ['', ...details])]
}
