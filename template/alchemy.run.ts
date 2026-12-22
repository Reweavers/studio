import * as Alchemy from 'alchemy'
import { ALCHEMY_DEV } from 'alchemy/Phase'
import * as RemovalPolicy from 'alchemy/RemovalPolicy'
import { Stage } from 'alchemy/Stage'
import * as Config from 'effect/Config'
import * as Effect from 'effect/Effect'
import * as Layer from 'effect/Layer'

import * as Cloudflare from '@alchemy.run/cloudflare'

import packageJson from './package.json' with { type: 'json' }

// NOTE: The stage that holds users' data. A stateful resource is retained there
// only, so a mistaken destroy of `prod` leaves its data in the account, while
// a preview stage is torn down whole. The studio's prod.yml deploys this stage:
// rename one and the other must follow.
const PRODUCTION_STAGE = 'prod'

const retainInProduction = RemovalPolicy.retain(
  Effect.map(Stage, stage => stage === PRODUCTION_STAGE),
)

export const Visits = Cloudflare.KV.Namespace('Visits').pipe(retainInProduction)

// NOTE: The commit this deploy builds: the studio's prod.yml and preview.yml
// set `STUDIO_COMMIT` to it, and it is `dev` when unset, as in local dev.
// `/api/version` answers it, and the studio's checks wait until it does, so
// they never pass on the version before, which can still answer right after
// a deploy. Every project keeps both halves (studio ADR 0007).
const commit = Effect.runSync(
  Config.String('STUDIO_COMMIT').pipe(Config.withDefault('dev')),
)

export const Website = Cloudflare.Website.EffectUI('Website', {
  main: 'src/worker.ts',
  env: {
    VISITS: Visits,
    CF_VERSION_METADATA: Cloudflare.Workers.VersionMetadata(),
    STUDIO_COMMIT: commit,
  },
  assets: { runWorkerFirst: ['/api/*'] },
})

export type WebsiteEnv = Cloudflare.InferEnv<typeof Website>

// NOTE: Local dev and the Worker test keep state on disk, so they need no
// Cloudflare account. Every other stage keeps it in the account's store.
const state = Layer.unwrap(
  Effect.gen(function* () {
    const dev = yield* Effect.orDie(ALCHEMY_DEV)
    return dev ? Alchemy.localState() : Cloudflare.state()
  }),
)

// NOTE: The stack's name keys its state in the account's store, which every
// project deploying to that account shares, so it is the project's own name:
// the setup script writes it into package.json.
export default Alchemy.Stack(
  packageJson.name,
  {
    providers: Cloudflare.providers(),
    state,
  },
  Effect.gen(function* () {
    const website = yield* Website

    return { url: website.url }
  }),
)
