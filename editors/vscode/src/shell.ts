/** What can go on in the next line. Parentheses are code or arithmetic, where << shifts bits. */
type Kind = 'single' | 'ansi' | 'double' | 'parameter' | 'backtick' | 'code' | 'arithmetic' | 'case'

interface HereDocument {
  end: string
  /** Whether tabs can stand before the end, as with <<-. */
  tabs: boolean
}

const CASE = /^case[ \t].{0,500}?[ \t]in([ \t]|$)/
/** What stands before a command, and not before the word "case" in an argument. */
const COMMAND_START = /(^|[;&|(){`]|\b(do|then|else))[ \t]*$/
const DELIMITER = /^<<(-?)[ \t]*((?:\\.|'[^']*'|"[^"]*"|[^\s;&|<>()'"\\])+)/

/**
 * The lines, counted from 0, that start in a text with several lines, a here-document or a subshell.
 * One open quote, as while somebody types, turns all texts behind it inside out. Then each function
 * starts anew, which can only show too many of them.
 */
export function linesInTexts(lines: string[], isFunction: (line: string) => boolean): Set<number> {
  const all = scan(lines, () => false)
  return new Set(all.isClosed ? all.found : scan(lines, isFunction).found)
}

function scan(lines: string[], startsAnew: (line: string) => boolean): { found: number[]; isClosed: boolean } {
  const found: number[] = []
  const open: Kind[] = []
  for (let line = 0; line < lines.length; line++) {
    if (open.length > 0) {
      if (startsAnew(lines[line])) open.length = 0
      else found.push(line)
    }
    for (const { end, tabs } of scanLine(lines[line], open)) {
      // A here-document without its end is none.
      const last = lines.findIndex((text, at) => at > line && (tabs ? text.replace(/^\t+/, '') : text) === end)
      while (line < last) found.push(++line)
    }
  }
  return { found, isClosed: open.length === 0 }
}

function isCase(text: string, at: number): boolean {
  return CASE.test(text.slice(at, at + 510)) && COMMAND_START.test(text.slice(Math.max(0, at - 10), at))
}

/** Updates what is open at the end of a line. Returns the ends of the here-documents that follow. */
function scanLine(text: string, open: Kind[]): HereDocument[] {
  const documents: HereDocument[] = []
  for (let at = 0; at < text.length; at++) {
    const kind = open.at(-1) ?? 'code'
    const isCode = kind === 'code' || kind === 'backtick' || kind === 'case'
    // Not behind a ")", because $(name)#1 is one word.
    const isWordStart = (): boolean => /^$|[\s;&|(]/.test(text[at - 1] ?? '')
    const char = text[at]
    const next = text[at + 1]
    if (kind === 'single' || kind === 'ansi') {
      if (char === "'") open.pop()
      else if (char === '\\' && kind === 'ansi') at++
    } else if (char === '\\') {
      at++
    } else if (char === '"') {
      if (kind === 'double') open.pop()
      else open.push('double')
    } else if (char === '`') {
      if (kind === 'backtick') open.pop()
      else open.push('backtick')
    } else if (char === '$' && next === '{') {
      open.push('parameter')
      at++
    } else if (char === '$' && next === "'" && kind !== 'double') {
      open.push('ansi')
      at++
    } else if ((char === '$' && next === '(') || (char === '(' && kind !== 'double' && kind !== 'parameter')) {
      if (char === '$') at++
      const isArithmetic = kind === 'arithmetic' && char !== '$'
      if (text[at + 1] === '(' || isArithmetic) open.push('arithmetic')
      else open.push('code')
    } else if (char === ')' && (kind === 'code' || kind === 'arithmetic')) {
      open.pop()
    } else if (char === '}' && kind === 'parameter') {
      open.pop()
    } else if (char === "'" && kind !== 'double') {
      open.push('single')
    } else if (char === '#' && isCode && isWordStart()) {
      break
    } else if (char === 'c' && isCode && open.length > 0 && isCase(text, at)) {
      // Its patterns have a closing parenthesis only, which would end a substitution.
      open.push('case')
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
