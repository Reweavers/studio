# A new workers.dev Worker answers 404 after deploy

Question from [Reweavers/studio#63](https://github.com/Reweavers/studio/issues/63). On scratch PR #54, a brand-new preview Worker's `workers.dev` URL answered 404, on its routes and its assets, for longer than the test's ~30 s of retries. About a minute later it answered 200.

Sources were read on 2026-12-11:
- Alchemy `2.0.0-beta.88`, the `alchemy` and `@alchemy.run/*` packages, as installed in `template/node_modules`.
- workers-sdk at commit [`4bdaacb`](https://github.com/cloudflare/workers-sdk/tree/4bdaacb4b8dd9ed85df1b3b2ff3653758be82178). Abbreviated below as `WS`.

## Short answer

- **Normal?** Probably yes, with medium confidence. Cloudflare documents that deployment changes take time to reach every location. It does not document how long a *new* `workers.dev` hostname takes to serve, or what it answers until then. Alchemy's source says a fresh `workers.dev` URL answers 404 while it propagates, and that this has been "observed to 404 for well over a minute". That is first-party evidence for Alchemy, but it is not Cloudflare's word.
- **Plan-dependent?** No documented difference between Free and Paid.
- **Our setup?** It is not a bug on our side, but our setup always meets the gap. Every PR gets a new Worker name, so a new hostname. Alchemy, like wrangler, reports the deploy done and returns a computed URL without waiting for that URL to serve.
- **Retry window.** Keep retrying on 404 only, for about 2–3 minutes. Vitest's `testTimeout` and `hookTimeout` are both 120 s, so wherever the wait goes, the limit there must be raised.

## 1. Is it normal?

What Cloudflare says:
- "Deployment changes take time to reach every location on Cloudflare's network" ([Versions & deployments](https://developers.cloudflare.com/workers/configuration/versions-and-deployments/)).
- Elsewhere: "up to a few seconds". It adds that "waiting a fixed time or testing one location does not prove that every location has the change" ([Version skew](https://developers.cloudflare.com/workers/versions-and-deployments/version-skew/)).
- The same page says an asset missing from the manifest a location has selected "can return a `404`". That page covers new versions of an existing Worker, not a new Worker.
- The [workers.dev page](https://developers.cloudflare.com/workers/configuration/routing/workers-dev/) says nothing about how long enabling takes, about DNS or certificates, or about what a request gets before the Worker serves.
- The API reference for `POST .../workers/scripts/{script_name}/subdomain` says only "Enable or disable a Worker script on the workers.dev subdomain". It does not say whether the change is applied asynchronously ([API](https://developers.cloudflare.com/api/resources/workers/subresources/scripts/subresources/subdomain/methods/create/)).
- [Preview URLs](https://developers.cloudflare.com/workers/configuration/previews/): "the URL is public and available after version creation". No timing is given.
- [Limits](https://developers.cloudflare.com/workers/platform/limits/) gives no propagation time.

What Alchemy's source says. This is the most specific first-party statement found, but it is Alchemy's observation, not Cloudflare's documentation:
- `@alchemy.run/test/src/Http.ts` L13–26: a new Worker's "`workers.dev` route, the script, and each binding … propagate to the edge independently and asynchronously". The first requests can return "`404` while the `workers.dev` subdomain / route is still propagating (Cloudflare serves its 'There is nothing here yet' placeholder)", or "`5xx` while the script is up but a binding it depends on isn't ready yet".
- `@alchemy.run/cloudflare/src/Alerting/Webhook.ts` L255–263: "fresh workers.dev URLs have been observed to 404 for well over a minute under heavy account-wide deploy load". Alchemy rides that out with a retry of about 2 minutes.
- `Workers/ObservabilityDestination.ts` L312–315 retries on the same grounds: "while the route propagates".

Wrangler hints at it without giving a figure:
- "Upload the script so it has time to propagate" ([WS `deploy-helpers/src/deploy/deploy.ts` L603](https://github.com/cloudflare/workers-sdk/blob/4bdaacb4b8dd9ed85df1b3b2ff3653758be82178/packages/deploy-helpers/src/deploy/deploy.ts#L603)).
- "It may take a few minutes for DNS records to update". Wrangler prints this only when it registers the *account's* subdomain ([WS `triggers/subdomain.ts` L377](https://github.com/cloudflare/workers-sdk/blob/4bdaacb4b8dd9ed85df1b3b2ff3653758be82178/packages/deploy-helpers/src/triggers/subdomain.ts#L377)).
- "If a new Preview URL does not work immediately, wait a few minutes and retry". This applies to *custom-domain* Preview domains only ([WS `triggers/deploy.ts` L54–55, L622–635](https://github.com/cloudflare/workers-sdk/blob/4bdaacb4b8dd9ed85df1b3b2ff3653758be82178/packages/deploy-helpers/src/triggers/deploy.ts#L54)).

## 2. Does the plan matter?

- No Cloudflare page I read separates Free from Paid on propagation or availability ([Limits](https://developers.cloudflare.com/workers/platform/limits/), [Versions & deployments](https://developers.cloudflare.com/workers/configuration/versions-and-deployments/), [Previews](https://developers.cloudflare.com/workers/configuration/previews/)).
- The only plan wording is that "your workers.dev subdomain is treated as a Free website" ([workers.dev](https://developers.cloudflare.com/workers/configuration/routing/workers-dev/)). That describes the zone, not the account's plan.

## 3. Is it our setup?

**What Alchemy calls for a new Worker, in order.** Line numbers are from `@alchemy.run/cloudflare/src/Workers/WorkerProvider.ts` unless named otherwise. Endpoint paths are from `@distilled.cloud/cloudflare/src/services/workers.ts`.

1. `GET /accounts/{id}/workers/subdomain` reads the account subdomain, cached (L1334–1350).
2. Assets:
   - `POST .../workers/scripts/{name}/assets-upload-session` with the manifest (`Workers/Assets.ts` L555).
   - `POST .../workers/assets/upload` for each missing bucket (`Assets.ts` L511).
   - The completion JWT is kept for the script upload (L3840–3853).
3. `PUT .../workers/scripts/{name}` uploads the script, its bindings and the assets JWT. It is retried on retryable errors (L953–988, called at L4245). This PUT is itself the deploy at 100%.
4. A settings read, retried for about 35 s on `WorkerNotFound`/`WorkerHasNoVersions`, which Alchemy calls "eventual-consistency blips" (L2360–2377).
5. `GET .../scripts/{name}/subdomain`. If that differs from the default `{enabled: true, previewsEnabled: true}` (L537–548), Alchemy sends `POST .../scripts/{name}/subdomain`. It retries on `WorkerNotFound`/500, because "Cloudflare's script registry is eventually consistent" (L4384–4416).
6. `GET .../scripts/{name}/deployments` reads the version id, retried on `WorkerNotFound` (L4574–4586).
7. It returns `url: urls[0]` (L4601). The URL is *computed* as `https://{name}.{subdomain}.workers.dev` (L1622–1641), never fetched.

Each call is awaited, so nothing is fire-and-forget at the API level. But the edge rollout behind each call is asynchronous, and nothing waits for it. Alchemy says so on purpose: "the provider returning before every edge PoP has converged is correct" (`@alchemy.run/test/src/Http.ts` L23–25).

**Wrangler does the same for a new Worker:**
1. `syncAssets` ([WS `deploy.ts` L360](https://github.com/cloudflare/workers-sdk/blob/4bdaacb4b8dd9ed85df1b3b2ff3653758be82178/packages/deploy-helpers/src/deploy/deploy.ts#L360)).
2. `PUT` script (L701).
3. `triggersDeploy` (L991), which `POST`s `{workerUrl}/subdomain`, retried on API failure ([WS `triggers/deploy.ts` L1115–1131](https://github.com/cloudflare/workers-sdk/blob/4bdaacb4b8dd9ed85df1b3b2ff3653758be82178/packages/deploy-helpers/src/triggers/deploy.ts#L1115)).
4. It prints the targets.

Wrangler neither probes the URL nor warns about `workers.dev` propagation.

**What our template adds:**
- **A new hostname per PR.** Alchemy's default Worker name is `{stack}-{id}-{stage}-{suffix}` (`alchemy/src/PhysicalName.ts` L68; `Workers/WorkerName.ts`). So `pr-<n>` always creates a new script and a new `workers.dev` hostname on the PR's first push. Later pushes update an existing one.
- **Nothing that makes the gap wider.** `template/alchemy.run.ts` keeps the default `workersDev` and adds no route or custom domain. The subdomain is enabled in the same reconcile, right after the PUT, as wrangler does it.
- **The test starts at once.** `template/test/worker.test.ts` begins requests as soon as `deploy(Stack)` returns.

## 4. What to do

- **There is no readiness API.** No Cloudflare API or doc offers a way to ask whether a hostname is live everywhere, and the docs warn that testing one location proves nothing ([Version skew](https://developers.cloudflare.com/workers/versions-and-deployments/version-skew/)). Polling the URL itself, as now, is the only check the sources support.
- **Version preview URLs are no better.** The version preview URL (`<8hex>-{name}.{sub}.workers.dev`, L1686–1695) is also a new hostname on every deploy, and nothing documents that it propagates faster.
- **Statuses: keep 404 only.** Alchemy's own helper also retries every `5xx` (`Http.ts` L35). Its reason is that bindings are not ready yet, and no Cloudflare source backs that. We have not seen it with KV either. Leave 5xx out until a preview shows it.
- **Window: about 2–3 minutes on 404**, for example every 5 s for up to 180 s. This rests on Alchemy's "well over a minute" and its own ~2-minute budget (`Webhook.ts` L255–276), and on the ~1 minute seen on #54. No Cloudflare source gives a bound.
- **Watch the timeouts.** `template/vitest.worker.config.ts` sets both `testTimeout` and `hookTimeout` to `120_000`. A 2-minute retry would be killed by Vitest with a timeout, not with the 404, so either way a limit is raised:
  - wait for readiness once, in the stack's `beforeAll`, with `hookTimeout` raised above the deploy time plus the window, and give each test a short retry;
  - or raise `testTimeout` above the window.

## Unanswered

- How long Cloudflare says a new `workers.dev` hostname takes to serve. No primary source gives a bound. "Up to a few seconds" covers deployment changes in general, and #54 exceeded it.
- What Cloudflare returns before then. The 404 with the "There is nothing here yet" page is stated only by Alchemy and seen by us. Cloudflare does not document it.
- Whether the 404 comes from the per-script subdomain toggle or from the script upload. Nothing settles which one is slow.
- Whether account-wide deploy load lengthens the gap. Only Alchemy says so.
- Any difference between Free and Paid: none is documented, and none is ruled out.
