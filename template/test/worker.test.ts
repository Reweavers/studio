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

afterAll.skipIf(stageNamedOutside)(destroy(Stack))

const Visits = Schema.Struct({ visits: Schema.Number })
const Version = Schema.Struct({ id: Schema.String })

// NOTE: A Worker just created on workers.dev can answer 404 for well over a
// minute, on its own routes and its assets alike, while its new hostname
// reaches Cloudflare's edge; each PR's preview is a new Worker, so it meets
// this every time. So before the tests the app and a Worker route are each
// asked every 5 seconds for up to 2 minutes, and within a test for up to 10
// seconds more. A 404 never reached the Worker, so it counted no visit and is
// asked again. Any other status fails at once. The studio's research notes:
// https://github.com/Reweavers/studio/blob/main/docs/research/workers-dev-404-after-deploy.md
const isNotServingYet = (error: HttpClientError.HttpClientError) =>
  error.reason._tag === 'StatusCodeError' &&
  error.reason.response.status === 404

// In a hook of its own, so the wait doesn't count against the deploy's or a
// test's timeout.
const retryUntilServing = { schedule: Schedule.spaced('5 seconds'), times: 24 }

// Within a test, after the Worker has served: a short grace for an edge
// location that hasn't caught up.
const retryBriefly = { schedule: Schedule.spaced('2 seconds'), times: 5 }

const getOk = (url: string, retry = retryBriefly) =>
  HttpClient.get(url).pipe(
    Effect.flatMap(HttpClientResponse.filterStatusOk),
    Effect.retry({ while: isNotServingYet, ...retry }),
  )

// The stack's url, once it has served.
const appUrl = beforeAll(
  Effect.gen(function* () {
    const { url } = yield* stack
    if (url === undefined) {
      return yield* Effect.die(new Error('The stack has no url'))
    }
    yield* getOk(url, retryUntilServing)
    yield* getOk(`${url}/api/version`, retryUntilServing)
    return url
  }),
  // Two waits of retryUntilServing's 2 minutes at most, though the second
  // starts once the hostname serves, with time to spare.
  { timeout: 270_000 },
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
