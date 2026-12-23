import { statSync } from 'node:fs'
import { join, relative } from 'node:path'

/** What to run in a file: all of it, or the functions that start at these 1-based lines. */
export interface Selection {
  path: string
  lines?: number[]
}

/** Where a project keeps bashunit, in the order in which they are tried. */
const PLACES = ['lib/bashunit', 'bashunit', 'node_modules/.bin/bashunit']

/**
 * The bashunit to start, relative to the folder: the setting, else the one of the project, else
 * the one in PATH.
 */
export function findExecutable(folder: string, setting: string): string {
  if (setting !== '') return setting
  const place = PLACES.find((path) => statSync(join(folder, path), { throwIfNoEntry: false })?.isFile())
  return place === undefined ? 'bashunit' : `./${place}`
}

/** The path of a file for the command line, where a dash at the start would make it an option. */
export function pathIn(folder: string, file: string): string {
  const path = relative(folder, file)
  return path.startsWith('-') ? `./${path}` : path
}

export function commandArguments(selections: Selection[], reportPath: string, extra: string[]): string[] {
  const paths = selections.flatMap(({ path, lines }) =>
    lines === undefined ? [path] : lines.map((line) => `${path}:${line}`)
  )
  // Without a path, bashunit runs all tests of the project.
  if (paths.length === 0) throw new Error('There is no test to run.')
  return ['test', ...extra, '--report-json', reportPath, ...paths]
}
