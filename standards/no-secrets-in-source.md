# Secrets never appear in source

**Rule.** A secret never appears in source code, the Alchemy stack's literals or a committed file: it reaches the Worker as a `Config.Redacted` value read from the environment at deploy time.

**Why.** Every project's repo is public, so a secret in a commit is published the moment it is pushed, and a value bound from `Config` is stored as `secret_text`, hidden in the dashboard.

**Source.** Cloudflare, [Workers best practices](https://developers.cloudflare.com/workers/best-practices/workers-best-practices/), "Store secrets with wrangler secret, not in source"; Alchemy, [Cloudflare secrets and env](https://alchemy.run/cloudflare/security/secrets-env).
