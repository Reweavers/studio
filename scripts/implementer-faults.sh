#!/usr/bin/env bash
#
# Proves that the implementer's model-free steps do what they must, run
# locally with no model and no GitHub. It misses concurrency across runs,
# and everything the live agent PR on `scratch` shows.
#
# - Picking the next ticket, scripts/implementer-pick.sh: a case `pick_*`
#   gives the event and its actors, STUDIO_PAUSED, the open issues labelled
#   `ready-for-agent` and the open PRs, and the decision must be $decision
#   (take, relay or skip);
#   on `take`, the issue must be $issue and, if set, the branch $branch.
#   The output must contain $expected, if set.
# - The posting step's texts, scripts/implementer-post.sh: a case `post_*`
#   gives the harness's outcome file and whether `pnpm check` passed. The
#   PR body (for `built`) or the questions comment (for `needs-info`) must
#   contain $expected and not $unexpected, and the printed `draft=` must be
#   $draft if set. A case `refuse_*` must exit non-zero, for an outcome file
#   the step won't post from.
#
# Usage: scripts/implementer-faults.sh [case ...]   (default: every case)

set -euo pipefail

studio_root="$(cd "$(dirname "$0")/.." && pwd)"
pick_script="$studio_root/scripts/implementer-pick.sh"
post_script="$studio_root/scripts/implementer-post.sh"
work="$(mktemp -d "${TMPDIR:-/tmp}/implementer-faults.XXXXXX")"
trap 'rm -rf "$work"' EXIT

cases=(
  pick_oldest_taken pick_issue_with_open_pr_passed_over pick_none_left_skipped
  pick_every_issue_has_a_pr_skipped pick_at_cap_skipped pick_app_pr_by_graphql_login_counts
  pick_humans_pr_not_counted pick_paused_skipped pick_paused_before_anything
  pick_dispatch_by_app_taken pick_dispatch_by_hand_taken pick_dispatch_by_outsider_skipped
  pick_agent_pr_closed_relayed pick_agent_pr_closed_by_app_relayed
  pick_agent_pr_closed_at_cap_relayed pick_agent_pr_closed_none_labelled_skipped
  pick_agent_pr_closed_by_outsider_skipped pick_agent_pr_closed_paused_skipped pick_label_by_app_skipped
  pick_label_by_outsider_skipped pick_rerun_by_outsider_skipped pick_unset_human_skipped
  pick_login_case_ignored pick_unknown_event_skipped pick_title_slug_trimmed
  post_built_ready post_built_checks_failed_draft post_built_unsure_listed post_built_names_the_run
  post_needs_info_questions post_mention_defused post_marker_defused post_issue_link_defused
  post_issue_url_defused post_gh_reference_defused
  refuse_not_json refuse_unknown_outcome refuse_empty_summary refuse_needs_info_without_questions
  refuse_unsure_not_strings refuse_checks_unknown
)

HUMAN='yarrow'
APP='reweavers-studio[bot]'

indent() { sed 's/^/       /'; }

# ── Pick cases ─────────────────────────────────────────────────────────────
# Each starts from a run the human started by applying `ready-for-agent`,
# not paused, with no labelled issue and no open PR, and changes what it
# needs with these helpers.

# issue NUMBER CREATED [TITLE]: an open issue labelled `ready-for-agent`.
issue() {
  issues="$(jq -c --argjson n "$1" --arg created "$2" --arg title "${3:-Ticket $1}" \
    '. + [{number: $n, title: $title, created: $created}]' <<<"$issues")"
}
# pr NUMBER AUTHOR [CLOSES...]: an open PR by AUTHOR, closing these issues.
pr() {
  local n="$1" author="$2"
  shift 2
  prs="$(jq -c --argjson n "$n" --arg author "$author" --args \
    '. + [{number: $n, author: $author, closes: ($ARGS.positional | map(tonumber))}]' "$@" <<<"$prs")"
}

case_pick_oldest_taken() {
  issue 9 2026-12-03T00:00:00Z
  issue 4 2026-12-01T00:00:00Z 'Add a score table'
  issue 7 2026-12-02T00:00:00Z
  decision=take issue=4 branch=studio/4-add-a-score-table
}

# An open PR closing a ticket, the human's or an agent's, puts it out of reach.
case_pick_issue_with_open_pr_passed_over() {
  issue 4 2026-12-01T00:00:00Z
  issue 7 2026-12-02T00:00:00Z
  pr 20 "$HUMAN" 4
  decision=take issue=7
}
case_pick_none_left_skipped() { decision=skip expected='No issue labelled ready-for-agent'; }
case_pick_every_issue_has_a_pr_skipped() {
  issue 4 2026-12-01T00:00:00Z
  pr 20 "$HUMAN" 4
  decision=skip
}
# The cap is 1: any open agent PR, whichever task opened it, holds the
# implementer back, and the tickets keep their labels.
case_pick_at_cap_skipped() {
  issue 4 2026-12-01T00:00:00Z
  pr 30 "$APP"
  decision=skip expected='cap'
}
# GraphQL names the app by its slug, REST as `<slug>[bot]`.
case_pick_app_pr_by_graphql_login_counts() {
  issue 4 2026-12-01T00:00:00Z
  pr 30 'Reweavers-Studio'
  decision=skip expected='cap'
}
case_pick_humans_pr_not_counted() {
  issue 4 2026-12-01T00:00:00Z
  pr 30 "$HUMAN"
  decision=take issue=4
}

# STUDIO_PAUSED, with any value, skips cleanly, ahead of every other rule.
case_pick_paused_skipped() {
  issue 4 2026-12-01T00:00:00Z
  paused=yes decision=skip expected='STUDIO_PAUSED'
}
case_pick_paused_before_anything() {
  pr 30 "$APP"
  paused=1 decision=skip expected='STUDIO_PAUSED'
}

# The actor check. The run a finished one sends, as a repository_dispatch,
# is the studio app's; a workflow_dispatch by hand is the human's.
case_pick_dispatch_by_app_taken() {
  issue 4 2026-12-01T00:00:00Z
  event=repository_dispatch actor="$APP" rerun_by="$APP" decision=take issue=4
}
case_pick_dispatch_by_hand_taken() {
  issue 4 2026-12-01T00:00:00Z
  event=workflow_dispatch decision=take issue=4
}
case_pick_dispatch_by_outsider_skipped() {
  issue 4 2026-12-01T00:00:00Z
  event=repository_dispatch actor=mallory rerun_by=mallory decision=skip
}

# Merging or closing an agent PR, the human's or the studio app's, relays: the
# run only dispatches the next, so no model runs on a pull_request event, and
# the cap is that run's to apply.
case_pick_agent_pr_closed_relayed() {
  issue 4 2026-12-01T00:00:00Z
  event=pull_request decision=relay
}
case_pick_agent_pr_closed_by_app_relayed() {
  issue 4 2026-12-01T00:00:00Z
  event=pull_request actor="$APP" rerun_by="$APP" decision=relay
}
case_pick_agent_pr_closed_at_cap_relayed() {
  issue 4 2026-12-01T00:00:00Z
  pr 30 "$APP"
  event=pull_request decision=relay
}
case_pick_agent_pr_closed_none_labelled_skipped() {
  pr 30 "$APP"
  event=pull_request decision=skip expected='No issue is labelled'
}
case_pick_agent_pr_closed_by_outsider_skipped() {
  issue 4 2026-12-01T00:00:00Z
  event=pull_request actor=mallory rerun_by=mallory decision=skip
}
case_pick_agent_pr_closed_paused_skipped() {
  issue 4 2026-12-01T00:00:00Z
  event=pull_request paused=1 decision=skip expected='STUDIO_PAUSED'
}
# Who may apply `ready-for-agent` is a dial that starts at the human only.
case_pick_label_by_app_skipped() {
  issue 4 2026-12-01T00:00:00Z
  actor="$APP" rerun_by="$APP" decision=skip
}
case_pick_label_by_outsider_skipped() {
  issue 4 2026-12-01T00:00:00Z
  actor=mallory rerun_by=mallory decision=skip
}
# A re-run by someone else is their run, whoever applied the label.
case_pick_rerun_by_outsider_skipped() {
  issue 4 2026-12-01T00:00:00Z
  rerun_by=mallory decision=skip
}
# With STUDIO_HUMAN_LOGIN unset, nobody is the human: not even an empty login.
case_pick_unset_human_skipped() {
  issue 4 2026-12-01T00:00:00Z
  human='' actor='' rerun_by='' decision=skip
}
case_pick_login_case_ignored() {
  issue 4 2026-12-01T00:00:00Z
  actor=Yarrow rerun_by=YARROW decision=take issue=4
}
case_pick_unknown_event_skipped() {
  issue 4 2026-12-01T00:00:00Z
  event=schedule decision=skip
}
case_pick_title_slug_trimmed() {
  issue 12 2026-12-01T00:00:00Z "  Players' scores: keep them across a reload, even after the game ends!"
  decision=take issue=12 branch=studio/12-players-scores-keep-them-across-a-reload
}

run_pick_case() {
  local name="$1" status=0 output got
  printf '%s\n' "$issues" >"$work/issues.json"
  printf '%s\n' "$prs" >"$work/prs.json"
  output="$(bash "$pick_script" --event "$event" --actor "$actor" --rerun-by "$rerun_by" \
    --human "$human" --app "$APP" --paused "$paused" \
    --issues "$work/issues.json" --prs "$work/prs.json" 2>&1)" || status=$?
  got="$(sed -n 's/^decision=//p' <<<"$output" | head -n 1)"
  if ((status != 0)) || [[ "$got" != "$decision" ]]; then
    echo "WRONG  $name: exit $status, decision '$got', not '$decision':"; indent <<<"$output"; return 1
  fi
  if [[ "$decision" == take ]]; then
    got="$(sed -n 's/^issue=//p' <<<"$output")"
    if [[ "$got" != "$issue" ]]; then
      echo "WRONG  $name: took issue '$got', not '$issue':"; indent <<<"$output"; return 1
    fi
    got="$(sed -n 's/^branch=//p' <<<"$output")"
    if [[ -n "$branch" && "$got" != "$branch" ]]; then
      echo "WRONG  $name: branch '$got', not '$branch':"; indent <<<"$output"; return 1
    fi
  fi
  if [[ -n "$expected" && "$output" != *"$expected"* ]]; then
    echo "WRONG  $name: the output doesn't contain '$expected':"; indent <<<"$output"; return 1
  fi
  echo "ok     $name"
}

# ── Post cases ─────────────────────────────────────────────────────────────
# Each sets $outcome, the harness's outcome file, and $checks, whether
# `pnpm check` passed on the branch (default passed), for issue #4.

RUN_URL='https://github.com/Reweavers/scratch/actions/runs/1/attempts/1'

# built [JQ]: a `built` outcome with JQ applied to change it.
built() {
  outcome="$(jq -cn '{outcome: "built", summary: "Adds the score table.", unsure: [], questions: []}' | jq -c "${1:-.}")"
}

case_post_built_ready() {
  built
  draft=false
  expected='Closes #4

Adds the score table.'
  unexpected='ready-for-human'
}

# `pnpm check` failed: a draft for the human, which review skips.
case_post_built_checks_failed_draft() {
  built
  checks=failed draft=true
  expected='`pnpm check` failed'
}
case_post_built_unsure_listed() {
  built '.unsure = ["Whether ties share a rank.", "The table'"'"'s width on phones."]'
  expected='**Unsure about:**

- Whether ties share a rank.
- The table'"'"'s width on phones.'
}
case_post_built_names_the_run() {
  built
  expected="[implementer]($RUN_URL)"
  unexpected='**Unsure about:**'
}
case_post_needs_info_questions() {
  outcome='{"outcome": "needs-info", "summary": "The ticket names no scoring rule.", "unsure": [],
    "questions": ["Which rule scores a full house?", "Does a tie share a rank?"]}'
  expected='The ticket names no scoring rule.

1. Which rule scores a full house?
2. Does a tie share a rank?'
  unexpected='Closes #4'
}
# The model wrote the text: no @mention notifies anyone, no HTML forges a
# hidden marker, and no issue reference links or closes an issue.
case_post_mention_defused() {
  built '.summary = "Thanks @yarrow."'
  expected='@​yarrow' unexpected='@yarrow'
}
case_post_marker_defused() {
  built '.unsure = ["<!-- studio:failure -->"]'
  expected='&lt;!-- studio:failure -->' unexpected='<!-- studio:failure'
}
case_post_issue_link_defused() {
  built '.summary = "Fixes #7 and closes Reweavers/scratch#8 too."'
  expected='Fixes #​7 and closes Reweavers/scratch#​8' unexpected='Fixes #7'
}
# GitHub also links, and a closing keyword closes, an issue's URL and GH-n.
case_post_issue_url_defused() {
  built '.summary = "Fixes https://github.com/Reweavers/scratch/issues/7 and https://github.com/Reweavers/scratch/pull/8."'
  expected='Fixes https://github.com/Reweavers/scratch/issues/​7 and https://github.com/Reweavers/scratch/pull/​8.'
  unexpected='issues/7'
}
case_post_gh_reference_defused() {
  built '.summary = "Fixes GH-7, and gh-8."'
  expected='Fixes GH-​7, and gh-​8.' unexpected='GH-7'
}
case_refuse_not_json() { outcome='Done!'; }
case_refuse_unknown_outcome() { built '.outcome = "partial"'; }
case_refuse_empty_summary() { built '.summary = " "'; }
case_refuse_needs_info_without_questions() { built '.outcome = "needs-info"'; }
case_refuse_unsure_not_strings() { built '.unsure = [3]'; }
case_refuse_checks_unknown() { built; checks=maybe; }

run_post_case() {
  local name="$1" status=0 output got
  printf '%s\n' "$outcome" >"$work/outcome.json"
  rm -f "$work/text.md"
  output="$(bash "$post_script" --outcome "$work/outcome.json" --issue 4 --checks "$checks" \
    --run-url "$RUN_URL" --text "$work/text.md" 2>&1)" || status=$?
  if [[ "$name" == refuse_* ]]; then
    if ((status == 0)); then
      echo "WRONG  $name: posted from an outcome it must refuse:"; indent <<<"$output"; return 1
    fi
    echo "ok     $name"
    return 0
  fi
  if ((status != 0)); then
    echo "WRONG  $name: exit $status:"; indent <<<"$output"; return 1
  fi
  got="$(sed -n 's/^draft=//p' <<<"$output")"
  if [[ -n "$draft" && "$got" != "$draft" ]]; then
    echo "WRONG  $name: draft '$got', not '$draft':"; indent <<<"$output"; return 1
  fi
  output+=$'\n'"$(cat "$work/text.md")"
  if [[ "$output" != *"$expected"* ]]; then
    echo "WRONG  $name: the output doesn't contain '$expected':"; indent <<<"$output"; return 1
  elif [[ -n "$unexpected" && "$output" == *"$unexpected"* ]]; then
    echo "WRONG  $name: the output contains '$unexpected':"; indent <<<"$output"; return 1
  fi
  echo "ok     $name"
}

selected=("$@")
[[ ${#selected[@]} -eq 0 ]] && selected=("${cases[@]}")

wrong=0
for name in "${selected[@]}"; do
  expected="" unexpected="" decision="" issue="" branch="" draft=""
  if [[ "$name" == pick_* ]]; then
    event=issues actor="$HUMAN" rerun_by="$HUMAN" human="$HUMAN" paused=""
    issues='[]' prs='[]'
    "case_$name"
    run_pick_case "$name" || wrong=1
    continue
  fi
  outcome="" checks=passed
  "case_$name"
  run_post_case "$name" || wrong=1
done

exit $wrong
