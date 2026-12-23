import assert from 'node:assert/strict'
import { test } from 'node:test'
import { setTimeout as sleep } from 'node:timers/promises'
import { startBashunit } from '../src/process.ts'

function start(script: string, onOutput: (text: string) => void = () => {}) {
  return startBashunit('/bin/sh', ['-c', script], '/', onOutput)
}

function isRunning(pid: number): boolean {
  try {
    return process.kill(pid, 0)
  } catch {
    return false
  }
}

/** A process that got a signal still has its number for a moment. */
async function isGoneSoon(pid: number): Promise<boolean> {
  for (let i = 0; i < 100 && isRunning(pid); i++) await sleep(50)
  return !isRunning(pid)
}

test('passes on the output and the exit code', async () => {
  let output = ''
  const { finished } = start('echo one; echo two >&2; exit 3', (text) => (output += text))
  assert.deepEqual(await finished, { exitCode: 3, stderr: 'two\n' })
  assert.deepEqual(output.split('\n').sort(), ['', 'one', 'two'])
})

test('gives no input to a test that reads it', { timeout: 10_000 }, async () => {
  const { finished } = start('cat')
  assert.equal((await finished).exitCode, 0)
})

test('also ends what the tests have started', { timeout: 10_000 }, async () => {
  let pid = 0
  const { finished, stop } = start('sleep 60 & echo $!; wait', (text) => {
    pid = Number(text)
    stop(5)
  })
  await finished
  assert.ok(pid > 0)
  assert.ok(await isGoneSoon(pid))
})

test('ends a test that ignores it by force, also when a later stop has more time', { timeout: 10_000 }, async () => {
  const { finished, stop } = start('trap "" TERM; echo ready; while :; do sleep 1; done', () => {
    stop(0.1)
    stop(60)
  })
  assert.equal((await finished).exitCode, null)
})

test('asks only once, because the second time interrupts the teardown', { timeout: 10_000 }, async () => {
  let output = ''
  const { finished, stop } = start('trap "echo asked" TERM; echo ready; sleep 1; sleep 1; echo end', (text) => {
    output += text
    if (text.includes('ready')) {
      setTimeout(() => stop(5), 200)
      setTimeout(() => stop(5), 500)
    }
  })
  await finished
  assert.equal(output.split('asked').length - 1, 1)
})

test('does not wait for a server that a test leaves behind', { timeout: 10_000 }, async (t) => {
  let output = ''
  const { finished } = start('sleep 30 & echo $!; exit 3', (text) => (output += text))
  t.after(() => process.kill(Number(output)))
  assert.equal((await finished).exitCode, 3)
  assert.equal(isRunning(Number(output)), true)
})

test('has all of a long output', async () => {
  let size = 0
  const script = 'i=0; while [ $i -lt 3000 ]; do echo "$i 0123456789 0123456789 0123456789"; i=$((i + 1)); done'
  const { finished } = start(script, (text) => (size += text.length))
  await finished
  assert.equal(size, 3000 * 34 + 10 + 90 * 2 + 900 * 3 + 2000 * 4)
})

test('sends nothing after the end, when the number can belong to another process', async (t) => {
  const { finished, stop } = start('exit 0')
  await finished
  const kill = t.mock.method(process, 'kill', () => true)
  stop(0)
  await sleep(20)
  assert.equal(kill.mock.callCount(), 0)
})
