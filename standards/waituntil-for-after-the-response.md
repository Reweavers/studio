# waitUntil only for work after the response

**Rule.** Use `ctx.waitUntil()` only for work that does not change the response, keep it inside its 30-second limit, and never destructure `ctx`.

**Why.** Work the response depends on must finish before it is sent, and a destructured `waitUntil` loses its `this` and throws "Illegal invocation".

**Source.** Cloudflare, [Workers best practices](https://developers.cloudflare.com/workers/best-practices/workers-best-practices/), "Use waitUntil for work after the response".
