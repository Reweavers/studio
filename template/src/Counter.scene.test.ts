import { Effect } from 'effect'
import { HtmlLocator, HtmlScene } from 'effect/ui/html/testing'
import { Locator } from 'effect/ui/testing'

import { describe, it } from '@effect/vitest'

import { Counter } from './Counter'

const increment = HtmlLocator.role('button', { name: '+' })
const decrement = HtmlLocator.role('button', { name: '-' })
const reset = HtmlLocator.role('button', { name: 'Reset' })
const count = (value: string) => Locator.text(value, { exact: true })

describe('Counter', () => {
  it.effect('renders the initial count and three buttons', () =>
    Effect.gen(function* () {
      const s = yield* HtmlScene.make(Counter, {})
      s.expect(count('0'))
        .toExist()
        .expect(increment)
        .toExist()
        .expect(decrement)
        .toExist()
        .expect(reset)
        .toExist()
    }),
  )

  it.effect('clicking + increments the displayed count', () =>
    Effect.gen(function* () {
      const s = yield* HtmlScene.make(Counter, {})
      s.click(increment)
        .expect(count('1'))
        .toExist()
        .click(increment)
        .expect(count('2'))
        .toExist()
    }),
  )

  it.effect('clicking - decrements the displayed count', () =>
    Effect.gen(function* () {
      const s = yield* HtmlScene.make(Counter, {})
      s.given({ count: 3 }).click(decrement).expect(count('2')).toExist()
    }),
  )

  it.effect('clicking - past zero produces a negative count', () =>
    Effect.gen(function* () {
      const s = yield* HtmlScene.make(Counter, {})
      s.click(decrement).expect(count('-1')).toExist()
    }),
  )

  it.effect('Reset returns the count to zero', () =>
    Effect.gen(function* () {
      const s = yield* HtmlScene.make(Counter, {})
      s.given({ count: 42 }).click(reset).expect(count('0')).toExist()
    }),
  )
})
