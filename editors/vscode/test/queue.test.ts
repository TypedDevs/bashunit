import assert from 'node:assert/strict'
import { test } from 'node:test'
import { setImmediate as next } from 'node:timers/promises'
import { onceMore } from '../src/queue.ts'

test('runs once more for all calls that come during a run', async () => {
  let runs = 0
  let finish = () => {}
  const run = onceMore(() => {
    runs++
    return new Promise<void>((resolve) => (finish = resolve))
  })

  const calls = [run(), run(), run()]
  assert.equal(runs, 1)
  finish()
  await next()
  assert.equal(runs, 2)
  finish()
  await Promise.all(calls)
  assert.equal(runs, 2)

  const later = run()
  assert.equal(runs, 3)
  finish()
  await later
})

test('runs again after a run that failed', async () => {
  let runs = 0
  const run = onceMore(async () => {
    runs++
    throw new Error('no folder')
  })
  await assert.rejects(run())
  await assert.rejects(run())
  assert.equal(runs, 2)
})
