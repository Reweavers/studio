# Stream bodies; cap the size of any you read whole

**Rule.** Stream request and response bodies through a Worker rather than reading them whole, and check the size limit before reading a body you must consume in full.

**Why.** A Worker has 128 MB of memory, so `await request.arrayBuffer()` on a large or hostile upload crashes the isolate for every request it serves.

**Source.** Cloudflare, [Workers best practices](https://developers.cloudflare.com/workers/best-practices/workers-best-practices/), "Stream request and response bodies".
