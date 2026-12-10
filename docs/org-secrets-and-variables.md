# Organisation secrets and variables

Every secret and variable the studio keeps at the organisation level, all with visibility "All repositories". Set at wiring step 1 by `scripts/wiring-step-1.sh`. Pass secrets to reusable workflows by name, never `secrets: inherit`.

## Secrets

| Name | Holds | Used by |
| --- | --- | --- |
| `STUDIO_APP_PRIVATE_KEY` | The studio app's private key (PEM) | Every task that mints a studio app token: a project's `pr.yml` and `comment.yml`, and the studio repo's `pr.yml`, pass it by name to their `review` job, a project's `issues.yml` to its `implementer` job, the studio's `upgrade-projects.yml` reads it directly, and `clock-loose-ends.yml` passes it by name to the loose-ends task |
| `CLAUDE_CODE_OAUTH_TOKEN` | The one-year token from `claude setup-token` | Every task with a model: a project's `pr.yml` and `comment.yml`, and the studio repo's `pr.yml`, pass it by name to their `review` job, and a project's `issues.yml` to its `implementer` job |
| `CLOUDFLARE_PREVIEW_API_TOKEN` | The preview account's account-owned API token | Preview deploys and destroys only: `pr.yml` passes it by name to its `preview` and `destroy` jobs |

## Variables

| Name | Holds | Used by |
| --- | --- | --- |
| `STUDIO_APP_CLIENT_ID` | The studio app's Client ID (`client-id` input of `actions/create-github-app-token`) | Every task that mints a studio app token |
| `CLAUDE_CODE_OAUTH_TOKEN_EXPIRES` | Expiry date of `CLAUDE_CODE_OAUTH_TOKEN`, as `YYYY-MM-DD` | The loose-ends task's "Renewals due" count, from 30 days before this date; unset counts as due. The task reads it through the `vars` context |
| `STUDIO_HUMAN_LOGIN` | The human's GitHub login | The checks job's ratchet verdict: a PR the human opened may add to an exception list or add an exemption. The actor check of every task with a model, the only login whose `/review` comment counts, and the only one whose `ready-for-agent` starts the implementer. The loose-ends task's Monday comment mentions it |
| `STUDIO_APP_LOGIN` | The studio app's login as a PR author, `<app slug>[bot]` | The checks job's ratchet verdict: an adoption or upgrade PR the studio app opened may do the same, and change studio-owned files. The actor check of every task with a model. Automated review: only its reviews count as review reports. `upgrade-projects.yml`: the author of its commits, by which it tells a `studio/upgrade` branch the human has taken over. The loose-ends task: the author of agent PRs and failure comments, and of its own Monday comments |
| `CLOUDFLARE_PREVIEW_ACCOUNT_ID` | The preview account's ID, passed to Alchemy as `CLOUDFLARE_ACCOUNT_ID` | Preview deploys and destroys |
| `STUDIO_PAUSED` | Any value while the human has taken the subscription's limits back; unset otherwise, and not set at wiring step 1 | Every task with a model skips while it is set, the implementer first among them, as does `upgrade-projects.yml`. Automated review and the loose-ends task never read it |

## Renewing the Claude token

Each year: run `claude setup-token`, set the secret `CLAUDE_CODE_OAUTH_TOKEN` again, then set `CLAUDE_CODE_OAUTH_TOKEN_EXPIRES` to one year from that day.

```sh
gh secret set CLAUDE_CODE_OAUTH_TOKEN --org <org> --visibility all
gh variable set CLAUDE_CODE_OAUTH_TOKEN_EXPIRES --org <org> --visibility all --body YYYY-MM-DD
```

Production Cloudflare tokens are not here: each project keeps its own in its `production` environment, as the secret `CLOUDFLARE_API_TOKEN` beside the production account's ID in the variable `CLOUDFLARE_ACCOUNT_ID`. The setup script stores both, and only `main.yml`'s deploy job, which runs in that environment, reads them. `main.yml` still passes the token by name: GitHub gives a reusable workflow an environment secret only when its caller passes it, and an empty string otherwise.
