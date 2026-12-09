import * as Config from 'effect/Config'
import * as Effect from 'effect/Effect'
import * as Option from 'effect/Option'
import * as Schedule from 'effect/Schedule'
import * as Schema from 'effect/Schema'
import * as HttpClient from 'effect/http/HttpClient'
import * as HttpClientResponse from 'effect/http/HttpClientResponse'
import * as HttpIncomingMessage from 'effect/http/HttpIncomingMessage'
import { expect } from 'vitest'

import * as Cloudflare from '@alchemy.run/cloudflare'
import * as Test from '@alchemy.run/test/Vitest'

import Stack from '../alchemy.run'

// NOTE: No `dev` flag here: `ALCHEMY_DEV=1` runs this file on local workerd, and
// with it unset the same file deploys to a real stage and tests that.
const { test, beforeAll, afterAll, deploy, destroy } = Test.make({
  providers: Cloudflare.providers(),
})

// NOTE: A stage named from outside, as the preview job names `pr-<n>` with
// `ALCHEMY_TEST_STAGE`, outlives the test: it is the PR's public preview, and
// the PR's `destroy` job removes it. Any other stage the test removes itself.
const stageNamedOutside = Option.isSome(
  Effect.runSync(Config.String('ALCHEMY_TEST_STAGE').pipe(Config.option)),
)

const stack = beforeAll(deploy(Stack))

const appUrl = Effect.gen(function* () {
  const { url } = yield* stack
  if (url === undefined) {
    return yield* Effect.die(new Error('The stack has no url'))
  }
  return url
})

afterAll.skipIf(stageNamedOutside)(destroy(Stack))

const Visits = Schema.Struct({ visits: Schema.Number })

const getVisits = (url: string) =>
  HttpClient.get(`${url}/api/visits`).pipe(
    Effect.flatMap(HttpClientResponse.filterStatusOk),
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

// NOTE: A Worker just created on workers.dev answers its own routes before it
// serves its static assets: `/` can answer 404 for some seconds. So the page is
// asked for again, every 2 seconds for up to 30, until it answers 200.
const getApp = (url: string) =>
  HttpClient.get(url).pipe(
    Effect.flatMap(HttpClientResponse.filterStatusOk),
    Effect.retry({ schedule: Schedule.spaced('2 seconds'), times: 15 }),
  )

test(
  'serves the app',
  Effect.gen(function* () {
    const url = yield* appUrl

    const response = yield* getApp(url)

    expect(yield* response.text).toContain('<div id="root">')
  }),
)
