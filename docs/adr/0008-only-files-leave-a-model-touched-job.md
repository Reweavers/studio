# Only file contents leave a model-touched job

A job in which a model ran code hands on nothing the posting job trusts beyond the contents of its files. The model's processes can outlive its step: anything else that job produces, a commit's author, message, trailers or parents, or how many commits there are, may be the model's doing. So the posting job, in a checkout no model ran code in, checks that the bundle is one commit on the base it expects and makes that commit anew from the bundle's tree alone, as the studio app, with a message the workflow writes. Rework does this since review found the hole on studio PR #70; the implementer since a retro on #12 found the same one there. It extends "Models don't post" in the spec: a model can't post, nor choose what a post says about who wrote what. Decided by the agent fixing the implementer on 2026-12-29, at the human's request; the human may overrule it.

## Considered Options

- **Trust the bundle's commit.** Simple, and what both workflows first did. A forged author stops rework on the PR for good; a planted `Studio-Rework:` trailer spends the rework cap; and the push carries whatever commits the bundle holds.
- **Check the bundle's commit: its author, message and trailers.** It enforces only the fields someone thought to check, and a new field the gates come to read, such as another trailer, is open until someone does.
- **Make the commit anew from the tree.** Chosen. What the gates read is the workflow's by construction, and the guard and ratchet already judge the files.

## Consequences

- The model's own commit message is lost: the implementer's commit takes the ticket's title, a rework commit a fixed message with its round. What the model wants to say goes in its outcome file, which the posting scripts read and refuse when malformed.
- One commit per run. A model that wants history can't have it.
- A step output written after the model started, such as whether `pnpm check` passed, is a claim too. It chooses wording and whether a PR opens as a draft, never what is pushed, where, or as whom; required checks run again on the PR. Outputs of steps that finished before the model started, such as the implementer's base commit, are the workflow's own.
- A new model-touched job hands on files or an outcome file and follows this.
- Sharpen follows it with one commit per proposal, not one per run, so the human can drop a proposal by dropping its commit. Its posting job counts the commits from the bundle itself, checks they are a straight line on its base, and remakes each from its tree alone, as the studio app, with its proposal's title from the outcome file. Added by the agent rebasing #77 on 2026-12-29.
