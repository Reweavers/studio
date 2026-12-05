# Bindings, not REST APIs, for Cloudflare services

**Rule.** Reach Cloudflare services (R2, KV, D1, Queues, Workflows, other Workers) from a Worker through bindings declared in the Alchemy stack, not through Cloudflare's REST API or a public URL.

**Why.** A binding needs no API token in the Worker, skips a network hop, and is declared in the stack, so the stage's resources and the code's access to them change together.

**Source.** Cloudflare, [Workers best practices](https://developers.cloudflare.com/workers/best-practices/workers-best-practices/), "Use bindings for Cloudflare services, not REST APIs" and "Use service bindings for Worker-to-Worker communication".
