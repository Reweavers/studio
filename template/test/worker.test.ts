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
import { resolveDev } from '@alchemy.run/test/Core'
import * as Test from '@alchemy.run/test/Vitest'

import Stack from '../alchemy.run'
import projectTests from './worker.project'

// NOTE: The Worker test. Studio-owned, as are vitest.worker.config.ts and
// scripts/check.sh, which run it: a project never changes this file, and the
// studio changes it in upgrade PRs. It deploys the stack, waits for it to
// serve and runs the studio's tests, which cover what the studio's workflows
// rely on. Then it runs the project's own Worker tests, in
// test/worker.project.ts, which the project owns (ADR 0006).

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

const Version = Schema.Struct({ id: Schema.String, commit: Schema.String })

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

const getVersion = Effect.fn('getVersion')(function* (
  url: string,
  retry = retryBriefly,
) {
  const response = yield* getOk(`${url}/api/version`, retry)
  return yield* HttpIncomingMessage.schemaBodyJson(Version)(response)
})

// Whether this run is on local workerd, decided as Test.make decides it: by
// `ALCHEMY_TEST_DEV`, else `ALCHEMY_DEV`.
const local = resolveDev({})

test(
  'serves the app',
  Effect.gen(function* () {
    const url = yield* appUrl

    const response = yield* getOk(url)

    // Any frontend: a page, not the template's markup.
    expect(response.status).toBe(200)
    expect(response.headers['content-type']).toMatch(/^text\/html/)
  }),
)

// The studio's prod.yml waits until `/api/version` answers the commit it
// deployed, so a project must answer it, and on a real stage a PR that breaks
// that fails here, not in its production deploy. preview.yml sets the commit
// as `STUDIO_COMMIT`, which the deploy above hands the Worker. Right after a
// deploy the version before can still answer, as it does on every push to a
// PR after the first, so it is asked again as long as the Worker was waited
// for. Locally `STUDIO_COMMIT` is unset and the Worker answers `dev`, so
// there any commit will do (studio ADR 0007).
test(
  'answers its version',
  Effect.gen(function* () {
    const url = yield* appUrl

    if (local) {
      const version = yield* getVersion(url)
      expect(version.commit).not.toBe('')
      return
    }

    const commit = yield* Config.String('STUDIO_COMMIT').pipe(
      Config.withDefault('dev'),
    )
    if (commit === '' || commit === 'dev') {
      return yield* Effect.die(
        new Error(
          "STUDIO_COMMIT is not set to a commit, so nothing says which version should answer: the studio's preview.yml sets it",
        ),
      )
    }
    const version = yield* getVersion(url).pipe(
      Effect.repeat({
        until: ({ commit: answered }) => answered === commit,
        ...retryUntilServing,
      }),
    )
    expect(version.commit).toBe(commit)
  }),
  { timeout: 150_000 },
)

// What test/worker.project.ts is given: the file's `test`, the app's URL once
// it serves, and a GET that expects a 2xx and asks again for a few seconds
// while the edge answers 404.
export interface WorkerTestContext {
  readonly test: Test.TestApi['test']
  readonly appUrl: typeof appUrl
  readonly getOk: (url: string) => ReturnType<typeof getOk>
}

projectTests({ test, appUrl, getOk: url => getOk(url) })
