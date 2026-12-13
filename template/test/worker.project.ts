import * as Effect from 'effect/Effect'
import * as Schema from 'effect/Schema'
import * as HttpIncomingMessage from 'effect/http/HttpIncomingMessage'
import { expect } from 'vitest'

import type { WorkerTestContext } from './worker.test'

// NOTE: This project's own Worker tests. test/worker.test.ts, which the studio
// owns, deploys the stack, waits for it to serve, runs the studio's tests and
// then calls this. It is the one place for Worker tests: the Worker gate fails
// on any other test file under test/. Split them into modules and call each
// from here. With none, keep a function that registers no test.

const Visits = Schema.Struct({ visits: Schema.Number })

export default function workerTests({
  test,
  appUrl,
  getOk,
}: WorkerTestContext): void {
  const getVisits = (url: string) =>
    getOk(`${url}/api/visits`).pipe(
      Effect.flatMap(HttpIncomingMessage.schemaBodyJson(Visits)),
    )

  test(
    'counts each visit',
    Effect.gen(function* () {
      const url = yield* appUrl

      const first = yield* getVisits(url)
      const second = yield* getVisits(url)

      // A preview stage keeps its count from earlier pushes, so the count is
      // compared with the one before it rather than with 1.
      expect(second.visits).toBe(first.visits + 1)
    }),
  )
}
