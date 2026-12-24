import assert from 'node:assert/strict'
import { test } from 'node:test'
import { findTests, titleOf } from '../src/discover.ts'

const names = (source: string): string[] => findTests(source).map(({ name }) => name)

test('finds each way to define a function', () => {
  const source = [
    'function test_one() {',
    '}',
    'test_two() {',
    '}',
    'function test_three',
    '{',
    '}',
    '  function test_four () { :; }',
    'test_año() ( : )'
  ].join('\n')
  assert.deepEqual(names(source), ['test_one', 'test_two', 'test_three', 'test_four', 'test_año'])
})

test('leaves out what bashunit does not run', () => {
  const source = [
    'test_called_only',
    'function set_up() { :; }',
    'function testLogin() { :; }',
    '# function test_comment() {',
    "cat <<'EOF'",
    'function test_in_a_text() {',
    'EOF',
    'cat <<-"END" <<OTHER',
    'function test_in_the_first() {',
    '\tEND',
    'function test_in_the_second() {',
    'OTHER',
    'grep x <<<"function test_in_a_here_string() {"',
    'function test_real() { :; }'
  ].join('\n')
  assert.deepEqual(names(source), ['test_real'])
})

test('finds the tests below something that looks like the start of a text', () => {
  const lines = [
    'assert_contains "cat <<EOF" "$output"',
    "grep '<<EOF' script.sh",
    'echo $((1 << BITS)) $(((2 + 1) << BITS))',
    '((mask = 1 << BITS))',
    'cat <<EOF',
    `echo "it's $(echo "it's <<EOF")"`,
    "echo $'it\\'s' \\' \\\"",
    "# it's a comment",
    `echo a#'b' $# \${#text} \${text#*\\'} "\${text:-'a}b'}"`,
    'case "$1" in a) echo "b" ;; esac',
    'text=$(case a in a) echo b ;; esac)',
    `text="$(case a in\n  a) echo "it's" ;;\n  (b) echo 'no "end"' ;;\nesac)"`,
    'text=$(echo case a in b)'
  ]
  for (const line of lines) {
    // The quotes below would end a text that is open by mistake, and hide the test for good.
    assert.deepEqual(names(`${line}\nfunction test_a() {\n}\necho '"'`), ['test_a'], line)
  }
  const word = ['text=$(echo in case of x in y)', 'function test_a() {', '}']
  assert.deepEqual(names([...word, 'b=$(', 'case a', 'in', 'a) ;;', 'esac', ')'].join('\n')), ['test_a'])
})

test('leaves out the functions in a text with several lines', () => {
  const texts = [
    ["printf '%s' '", "'"],
    ['echo "$(printf "a")', '"'],
    ["echo $'it\\'s", "'"],
    ['text="$(cat <<EOF', "it's not \"closed", 'EOF', ')"'],
    ['text=$(cat <<\'EOF\' | sort', 'EOF', ')'],
    ['cat <<E"O"F', 'EOF'],
    ['text=`echo "', '"`'],
    ['(', ')'],
    ['page=$(name)#"', '"']
  ]
  for (const [start, ...end] of texts) {
    const source = [start, 'function test_in_a_text() {', ...end, 'function test_real() {'].join('\n')
    assert.deepEqual(names(source), ['test_real'], start)
  }
})

test('finds the tests while a text has no end, because somebody still types it', () => {
  const source = ['echo "a', 'function test_a() {', '}', 'b=$(date', 'function test_b() {', '}', "echo '"]
  assert.deepEqual(names(source.join('\n')), ['test_a', 'test_b'])
  // An open quote turns all texts behind it inside out.
  const four = ['a', 'b', 'c', 'd'].map((name) => `function test_${name}() {\n  assert_same "x" 'y'\n}`).join('\n')
  for (const typed of ['assert_same "x', "assert_same 'x", 'echo $(date', 'cat <<EOF', 'x=${y']) {
    const text = four.replace(`assert_same "x" 'y'`, typed)
    assert.deepEqual(names(text), ['test_a', 'test_b', 'test_c', 'test_d'], typed)
  }
})

test('knows the line and the tags of a test', () => {
  const source = [
    '#!/usr/bin/env bash',
    '# @tags api, unit',
    '',
    '# @tag slow',
    '# @tag api',
    'function test_a() {',
    '}',
    'function test_b() {',
    '}'
  ].join('\n')
  assert.deepEqual(findTests(source), [
    { name: 'test_a', title: 'A', line: 5, tags: ['api', 'unit', 'slow'] },
    { name: 'test_b', title: 'B', line: 7, tags: ['api', 'unit'] }
  ])
})

test('titles look like those of bashunit', () => {
  assert.equal(titleOf('test_adds_two_numbers'), 'Adds two numbers')
  assert.equal(titleOf('test_über_uns'), 'über uns')
})
