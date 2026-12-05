# No request-scoped state in module scope

**Rule.** In a Worker, never keep request-scoped data in a module-level variable: pass it through arguments, the Effect context or `env`.

**Why.** Cloudflare reuses an isolate across requests, so a module-level variable set for one request leaks into the next, one user's data reaching another.

**Source.** Cloudflare, [Workers best practices](https://developers.cloudflare.com/workers/best-practices/workers-best-practices/), "Do not store request-scoped state in global scope".
