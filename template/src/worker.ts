import { Effect, Schema } from 'effect'

import type { WebsiteEnv } from '../alchemy.run'

const VISITS_KEY = 'visits'

// The count as the store holds it: a whole number written as a string.
const StoredVisits = Schema.FiniteFromString.pipe(
  Schema.check(Schema.isInt(), Schema.isGreaterThanOrEqualTo(0)),
)

// A read or a write of the count rejected: the store didn't answer.
class VisitsStoreFailed extends Schema.TaggedError<VisitsStoreFailed>()(
  'VisitsStoreFailed',
  { cause: Schema.Defect() },
) {}

const countVisit = Effect.fn('countVisit')(function* (env: WebsiteEnv) {
  // The binding's calls can reject, so they go through tryPromise.
  const stored = yield* Effect.tryPromise({
    try: () => env.VISITS.get(VISITS_KEY),
    catch: cause => new VisitsStoreFailed({ cause }),
  })
  const visits = yield* Schema.decodeUnknownEffect(StoredVisits)(
    stored ?? '0',
  ).pipe(
    Effect.catch(() =>
      Effect.logWarning('The stored visits were not a count; starting from 0', {
        stored,
      }).pipe(Effect.as(0)),
    ),
  )
  const next = visits + 1
  yield* Effect.tryPromise({
    try: () => env.VISITS.put(VISITS_KEY, String(next)),
    catch: cause => new VisitsStoreFailed({ cause }),
  })
  return next
})

export default {
  async fetch(request: Request, env: WebsiteEnv): Promise<Response> {
    const url = new URL(request.url)

    // The studio's checks ask this for the commit: see alchemy.run.ts.
    if (url.pathname === '/api/version') {
      return Response.json({
        id: env.CF_VERSION_METADATA.id,
        commit: env.STUDIO_COMMIT,
      })
    }

    if (url.pathname === '/api/visits') {
      return Effect.runPromise(
        countVisit(env).pipe(
          Effect.map(visits => Response.json({ visits })),
          Effect.catchTag('VisitsStoreFailed', error =>
            Effect.logError('The visits store failed', {
              cause: error.cause,
            }).pipe(
              Effect.as(
                Response.json(
                  { error: 'The visit count is unavailable' },
                  { status: 503 },
                ),
              ),
            ),
          ),
        ),
      )
    }

    return env.ASSETS.fetch(request)
  },
}
