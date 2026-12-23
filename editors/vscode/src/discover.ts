/** A test function in a file, with 0-based lines. */
export interface TestFunction {
  name: string
  title: string
  line: number
  tags: string[]
}

const NAME = String.raw`(test_[^\s(){}<>;&|$"'\x60\\]*)`
const DEFINITION = new RegExp(
  String.raw`^[ \t]*(?:function[ \t]+${NAME}[ \t]*(?:\([ \t]*\))?|${NAME}[ \t]*\([ \t]*\))[ \t]*(?:[{(#]|$)`
)
const TAG = /^[ \t]*#[ \t]*@tag[ \t]+(.+?)[ \t]*$/
const FILE_TAGS = /^[ \t]*#[ \t]*@tags[ \t]+(.+?)[ \t]*$/
const HEREDOC = /(?:^|[^<])<<(-?)[ \t]*(?:'([^']+)'|"([^"]+)"|\\?([A-Za-z_][\w.-]*))/g

/** Finds the test functions of a file without running it, as bashunit would name them. */
export function findTests(source: string): TestFunction[] {
  const tests = new Map<string, TestFunction>()
  const fileTags: string[] = []
  let tags: string[] = []
  const heredocs: { end: string; tabs: boolean }[] = []

  source.split(/\r?\n/).forEach((text, line) => {
    const heredoc = heredocs[0]
    if (heredoc) {
      if ((heredoc.tabs ? text.replace(/^\t+/, '') : text) === heredoc.end) heredocs.shift()
      return
    }

    const comment = /^[ \t]*#/.test(text)
    if (comment) {
      const tag = TAG.exec(text)
      if (tag) tags.push(tag[1])
      const list = FILE_TAGS.exec(text)
      if (list) fileTags.push(...list[1].split(/[ \t,]+/))
      return
    }

    const definition = DEFINITION.exec(text)
    if (definition) {
      const name = definition[1] ?? definition[2]
      // The second of two functions with one name replaces the first.
      tests.delete(name)
      tests.set(name, { name, title: titleOf(name), line, tags })
    }
    if (text.trim() !== '') tags = []
    for (const [, dash, single, double, plain] of text.matchAll(HEREDOC)) {
      heredocs.push({ end: single ?? double ?? plain, tabs: dash === '-' })
    }
  })

  return [...tests.values()].map((test) => ({ ...test, tags: [...new Set([...fileTags, ...test.tags])] }))
}

/** The name that bashunit prints for a function: "Adds two numbers" for test_adds_two_numbers. */
export function titleOf(name: string): string {
  return name
    .replace(/^test_/, '')
    .replace(/_/g, ' ')
    .replace(/^[a-z]/, (letter) => letter.toUpperCase())
}
