import { Effect } from 'effect'
import { Head } from 'effect/ui'
import { Story } from 'effect/ui/testing'

import { assert, describe, it } from '@effect/vitest'

import { Counter, CounterMessage } from './Counter'

describe('Counter', () => {
  it.effect('ClickedIncrement adds one to the count', () =>
    Effect.gen(function* () {
      const s = yield* Story.make(Counter, {})
      s.send(CounterMessage.ClickedIncrement())
      assert.strictEqual(s.model.count, 1)
    }),
  )

  it.effect('ClickedDecrement subtracts one from the count', () =>
    Effect.gen(function* () {
      const s = yield* Story.make(Counter, {})
      s.given({ count: 5 }).send(CounterMessage.ClickedDecrement())
      assert.strictEqual(s.model.count, 4)
    }),
  )

  it.effect('ClickedDecrement past zero produces a negative count', () =>
    Effect.gen(function* () {
      const s = yield* Story.make(Counter, {})
      s.send(CounterMessage.ClickedDecrement())
      assert.strictEqual(s.model.count, -1)
    }),
  )

  it.effect('ClickedReset sets the count back to zero', () =>
    Effect.gen(function* () {
      const s = yield* Story.make(Counter, {})
      s.given({ count: 99 }).send(CounterMessage.ClickedReset())
      assert.strictEqual(s.model.count, 0)
    }),
  )

  it.effect('successive Messages accumulate as expected', () =>
    Effect.gen(function* () {
      const s = yield* Story.make(Counter, {})
      s.send(CounterMessage.ClickedIncrement())
        .send(CounterMessage.ClickedIncrement())
        .send(CounterMessage.ClickedIncrement())
        .send(CounterMessage.ClickedDecrement())
      assert.strictEqual(s.model.count, 2)
      s.send(CounterMessage.ClickedReset())
      assert.strictEqual(s.model.count, 0)
    }),
  )

  it('titles the page with the count', () => {
    assert.deepStrictEqual(Story.head(Counter, { count: 3 }), [
      Head.title('Counter: 3'),
    ])
  })
})
