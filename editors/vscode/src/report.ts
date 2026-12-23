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
    throw new Error('The extension needs a bashunit after version 0.53.0.')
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
