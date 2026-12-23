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
