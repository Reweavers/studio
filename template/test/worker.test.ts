import * as Config from 'effect/Config'
import * as Effect from 'effect/Effect'
import * as Option from 'effect/Option'
import * as Schedule from 'effect/Schedule'
import * as Schema from 'effect/Schema'
import * as HttpClient from 'effect/http/HttpClient'
import type * as HttpClientError from 'effect/http/HttpClientError'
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
const Version = Schema.Struct({ id: Schema.String })

// NOTE: A Worker just created on workers.dev can answer 404 for some seconds,
// on its own routes and its assets alike, before it serves at all. A 404 never
// reached the Worker, so it counted no visit and is asked again, every 2
// seconds for up to 30. Any other status fails at once.
const isNotServingYet = (error: HttpClientError.HttpClientError) =>
  error.reason._tag === 'StatusCodeError' &&
  error.reason.response.status === 404

const getOk = (url: string) =>
  HttpClient.get(url).pipe(
    Effect.flatMap(HttpClientResponse.filterStatusOk),
    Effect.retry({
      while: isNotServingYet,
      schedule: Schedule.spaced('2 seconds'),
      times: 15,
    }),
  )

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

test(
  'serves the app',
  Effect.gen(function* () {
    const url = yield* appUrl

    const response = yield* getOk(url)

    expect(yield* response.text).toContain('<div id="root">')
  }),
)

test(
  'answers its version',
  Effect.gen(function* () {
    const url = yield* appUrl

    const version = yield* getOk(`${url}/api/version`).pipe(
      Effect.flatMap(HttpIncomingMessage.schemaBodyJson(Version)),
    )

    // Whether it is this deploy's version is prod.yml's question: right after
    // a deploy, the one before can still answer.
    expect(version.id).not.toBe('')
  }),
)
