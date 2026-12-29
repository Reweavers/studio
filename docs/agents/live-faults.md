# Live deliberate faults

A wiring ticket's "Deliberate faults:" list is shown live on the scratch project, `Reweavers/scratch`: each fault is made to happen for real, and the step must stop it. The worked example is #12 (evidence comment on the ticket; studio PRs #71, #72, #73; scratch PRs #64, #66, #68, #70).

Every outward action (a ticket made or labelled, a push, a close, a comment) is confirmed with the user first, and the user merges every studio PR. Each fault spends model usage: an implementer run, a review, and every rework round.

## 1. Plan

For each fault, write down: the scratch ticket that reaches it, what plants it, and the gate decision and reason that show it stopped. Prefer reaching a real limit (three failing rounds reach rework's cap) to changing a constant: a faults script tests the constant, so `CAP=0` turns the studio's CI red.

Done when every listed fault has a ticket, a plant and an expected decision, and the user has agreed the plan.

## 2. Plant

Projects call the studio's reusable workflows at `@main`, and each run reads its task at that commit, so a fault is planted in a task definition (`tasks/<task>/task.md`) by a **temporary studio PR**. Changing scratch's own workflows fails its `checks / pnpm check`, since those are studio-owned files the ratchet refuses to see changed.

- Note the pre-fault commit of `main`: the restore is checked against it.
- A failed automated review needs a breach no check catches and review reliably blocks; a natural ticket often passes review. #12 had the implementer task plant one: request data in a module-scope `let`, sent back in a response header ("No request-scoped state in module scope").
- Several faults share one PR by keying each on a phrase in the ticket's title, such as "cap test" or "exception-line test"; any other title runs the task as before.
- The PR's Merge Danger names the blast radius: every project's runs of that task, until the restore.

Done when the user has merged it.

## 3. Run each fault

One fault at a time:

1. Create the scratch ticket (keyed title, if any) and label it `ready-for-agent`.
2. Follow each commit's runs with `scripts/wait-for-runs.sh Reweavers/scratch COMMIT` in the background: it prints each gate's decision and reason as a notice under the gate's job.
3. A fault that needs the human, such as a human push stopping rework, is a commit pushed to the agent PR's branch with the user's own `gh` login, after asking.
4. Close the agent PR unmerged, with a comment naming the ticket and the fault it showed, then close the ticket as "not planned" with a comment. The implementer takes no new ticket while an agent PR is open, so this comes before the next fault.

Done when each fault has its PR, its commits and the decision that stopped it, or is marked not checked live with why.

## 4. Restore

A **restore PR** takes every temporary line out. Keyed lines let a ticket's title override a task's rules, so remove them entirely: `git diff <pre-fault commit> -- tasks/` is empty. A check that needs the restored tasks, such as re-arming after a hand-over, runs once it merges.

Done when the user has merged it and the diff is empty.

## 5. Evidence

Comment on the studio ticket: one line per fault with the scratch PR, the commits and the gate's decision or reason; then anything also seen live; then what was not checked live and what covers it instead. The human closes the ticket.

Done when the comment is posted.

## 6. Tidy

Every test PR and ticket on scratch is closed, and no fault remains in `tasks/`.

## Reference

- **Faults are live for every project** from the temporary PR's merge to the restore's: no real ticket gets `ready-for-agent` meanwhile.
- **"Re-run all jobs"** re-resolves `@main`, so a re-run uses the current task definitions.
- **Review skips a head commit it already reviewed** ("comment /review to force another"), and gates downstream read its existing check, so a re-run reuses that conclusion.
