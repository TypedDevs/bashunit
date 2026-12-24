/** What can go on in the next line. Parentheses are code or arithmetic, where << shifts bits. */
type Kind = 'single' | 'ansi' | 'double' | 'parameter' | 'backtick' | 'code' | 'arithmetic' | 'case'

const CASE = /^case[ \t].*[ \t]in([ \t]|$)/
const DELIMITER = /^<<(-?)[ \t]*((?:\\.|'[^']*'|"[^"]*"|[^\s;&|<>()'"\\])+)/

/** So many texts without an end only exist in a file that is no script. */
const MOST_PASSES = 100

/** The lines, counted from 0, that start in a text with several lines, a here-document or a subshell. */
export function linesInTexts(lines: string[]): Set<number> {
  const inside = new Set<number>()
  let first = 0
  for (let pass = 0; pass < MOST_PASSES && first < lines.length; pass++) {
    const { found, broken } = scan(lines, first)
    for (const line of found) if (line <= broken) inside.add(line)
    // A text without an end is none, for example while somebody types it.
    first = broken + 1
  }
  return inside
}

/** Goes through the lines from the first one, where nothing is open, to the start of what has no end. */
function scan(lines: string[], first: number): { found: number[]; broken: number } {
  const found: number[] = []
  const open: { kind: Kind; line: number }[] = []
  for (let line = first; line < lines.length; line++) {
    if (open.length > 0) found.push(line)
    for (const { end, tabs } of scanLine(lines[line], open, line)) {
      const last = lines.findIndex((text, at) => at > line && (tabs ? text.replace(/^\t+/, '') : text) === end)
      while (line < last) found.push(++line)
    }
  }
  return { found, broken: open[0]?.line ?? lines.length }
}

/** Updates what is open at the end of a line. Returns the ends of the here-documents that follow. */
function scanLine(text: string, open: { kind: Kind; line: number }[], line: number): { end: string; tabs: boolean }[] {
  const documents: { end: string; tabs: boolean }[] = []
  const push = (kind: Kind): number => open.push({ kind, line })
  for (let at = 0; at < text.length; at++) {
    const kind = open.at(-1)?.kind ?? 'code'
    const isCode = kind === 'code' || kind === 'backtick' || kind === 'case'
    const isWordStart = (): boolean => /^$|[\s;&|()]/.test(text[at - 1] ?? '')
    const char = text[at]
    const next = text[at + 1]
    if (kind === 'single' || kind === 'ansi') {
      if (char === "'") open.pop()
      else if (char === '\\' && kind === 'ansi') at++
    } else if (char === '\\') {
      at++
    } else if (char === '"') {
      if (kind === 'double') open.pop()
      else push('double')
    } else if (char === '`') {
      if (kind === 'backtick') open.pop()
      else push('backtick')
    } else if (char === '$' && next === '{') {
      push('parameter')
      at++
    } else if (char === '$' && next === "'" && kind !== 'double') {
      push('ansi')
      at++
    } else if ((char === '$' && next === '(') || (char === '(' && kind !== 'double' && kind !== 'parameter')) {
      if (char === '$') at++
      const isArithmetic = kind === 'arithmetic' && char !== '$'
      if (text[at + 1] === '(' || isArithmetic) push('arithmetic')
      else push('code')
    } else if (char === ')' && (kind === 'code' || kind === 'arithmetic')) {
      open.pop()
    } else if (char === '}' && kind === 'parameter') {
      open.pop()
    } else if (char === "'" && kind !== 'double') {
      push('single')
    } else if (char === '#' && isCode && isWordStart()) {
      break
    } else if (char === 'c' && isCode && open.length > 0 && isWordStart() && CASE.test(text.slice(at))) {
      // Its patterns have a closing parenthesis only, which would end a substitution.
      push('case')
    } else if (char === 'e' && kind === 'case' && isWordStart() && /^esac\b/.test(text.slice(at))) {
      open.pop()
    } else if (char === '<' && next === '<' && isCode) {
      const [start, dash, word] = DELIMITER.exec(text.slice(at)) ?? ['<<<', '', '']
      if (word) documents.push({ end: word.replace(/\\(.)|['"]/g, '$1'), tabs: dash === '-' })
      at += start.length - 1
    }
  }
  return documents
}
