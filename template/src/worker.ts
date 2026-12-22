import { Effect, Schema } from 'effect'

import type { WebsiteEnv } from '../alchemy.run'

const VISITS_KEY = 'visits'

// The count as the store holds it: a whole number written as a string.
const StoredVisits = Schema.FiniteFromString.pipe(
  Schema.check(Schema.isInt(), Schema.isGreaterThanOrEqualTo(0)),
)

const countVisit = Effect.fn('countVisit')(function* (env: WebsiteEnv) {
  const stored = yield* Effect.promise(() => env.VISITS.get(VISITS_KEY))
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
  yield* Effect.promise(() => env.VISITS.put(VISITS_KEY, String(next)))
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
      return Response.json({ visits: await Effect.runPromise(countVisit(env)) })
    }

    return env.ASSETS.fetch(request)
  },
}
