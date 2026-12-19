#!/usr/bin/env bash
#
# Proves that the loose-ends tally, scripts/loose-ends-tally.sh, counts each
# kind of loose end, keeps the 30-day renewal window and follows the Monday
# comment rule, run locally with no GitHub: a found file as
# scripts/loose-ends-gather.sh writes it in, the issue body and the Monday
# comment, or none, out. It misses the searches themselves.
#
# Each case edits a found file that starts with the studio repo and one
# project, `scratch`, holding nothing, on a Wednesday, with the token's
# expiry a year off. It sets:
#
# - $expected and $unexpected: text the body must, and must not, contain;
# - $comment: yes if a Monday comment is due, no otherwise (default no), and
#   $expected_comment, text it must contain;
# - $json: a jq test the body's JSON block must pass;
# - $refuse: set to make the tally's refusal the case's pass.
#
# Usage: scripts/loose-ends-faults.sh [case ...]   (default: every case)

set -euo pipefail

studio_root="$(cd "$(dirname "$0")/.." && pwd)"
tally="$studio_root/scripts/loose-ends-tally.sh"
work="$(mktemp -d "${TMPDIR:-/tmp}/loose-ends-faults.XXXXXX")"
trap 'rm -rf "$work"' EXIT

cases=(
  allow_nothing unbuilt_kinds_count_zero
  waiting_issue waiting_draft_pr questions_issue questions_on_pr_not_counted
  awaiting_review_with_oldest awaiting_review_skips_drafts_and_the_humans
  stale_claim stale_claim_with_run_in_progress
  failure_latest failure_followed_up failure_app_comment_without_marker failure_marker_not_by_app failure_app_login_forms
  failed_scheduled_this_week failed_scheduled_older_not_counted
  sharpen_held_over_7_days sharpen_open_7_days_not_counted sharpen_other_branch_not_counted
  schedule_off_for_inactivity schedule_off_by_hand_not_counted
  behind_template behind_template_stamp_unknown alerts_per_project
  renewal_at_30_days renewal_at_31_days_not_counted renewal_expired renewal_unset
  monday_comment monday_comment_change monday_already_commented
  monday_commented_last_week monday_all_zero_no_comment not_monday_no_comment
  week_kept_through_the_week week_moves_on_a_new_week previous_body_unreadable
  title_defused json_lists_each refuse_missing_field refuse_bad_now
)

APP='reweavers-studio[bot]'
WEDNESDAY='2026-12-09T06:00:00Z'
MONDAY='2026-12-14T06:00:00Z'
STUDIO='https://github.com/Reweavers/studio'
SCRATCH='https://github.com/Reweavers/scratch'

# ── Helpers for building a case ────────────────────────────────────────────

# found JQ: apply JQ to the found file.
found() {
  jq "$1" "$work/found.json" >"$work/found.next" && mv "$work/found.next" "$work/found.json"
}

# item REPO FIELD JQ: add to REPO's FIELD list one entry: an open issue
# in scratch, made yesterday by the human, unlabelled and uncommented, as
# the gather step gives it, with JQ applied to change it.
item() {
  local entry
  entry="$(jq -cn --arg url "$SCRATCH/issues/7" '{type: "issue", url: $url, title: "A loose end",
    created: "2026-12-08T06:00:00Z", draft: false, author: "yarrow", head: null, labels: [], last_comment: null}' | jq -c "$3")"
  found "(.repos[] | select(.name == \"$1\") | .$2) += [$entry]"
}

# previous TOTAL OF [THIS_TOTAL THIS_OF]: the issue's body as the last run
# left it, its JSON block holding TOTAL loose ends in the week of OF and, if
# given, THIS_TOTAL in the week of THIS_OF, the later one as this week's.
previous() {
  local last this=null
  last="$(jq -cn --arg of "$2" --argjson n "$1" '{of: $of, totals: {all: $n, waiting: $n}}')"
  if (($# > 2)); then this="$(jq -cn --arg of "$4" --argjson n "$3" '{of: $of, totals: {all: $n, waiting: $n}}')"; fi
  printf 'Refreshed.\n\n```json\n%s\n```\n' \
    "$(jq -n --argjson last "$last" --argjson this "$this" '{weeks: {this: ($this // $last), last: (if $this then $last else null end)}}')" \
    >"$work/previous.md"
}

# ── Cases ──────────────────────────────────────────────────────────────────

# The body opens with the date and the restart command.
case_allow_nothing() {
  expected='**Refreshed 2026-12-09 06:00 UTC.** If that is more than a day ago, the clocks have stopped: run `scripts/wake.sh`'
  json='.total == 0 and (.kinds | length) == 13'
}
case_unbuilt_kinds_count_zero() {
  expected='| Ratchet skips (not built yet) | – | 0 | 0 |'
  json='[.kinds[] | select(.built | not) | .id] == ["ratchet_skips", "upgrade_held"]'
}

case_waiting_issue() {
  item scratch open '.labels = ["ready-for-human"]'
  expected="| Waiting on the human | [0]($STUDIO/issues?q=is%3Aopen%20label%3Aready-for-human) | [1]($SCRATCH/issues?q=is%3Aopen%20label%3Aready-for-human) | 1 |"
}
case_waiting_draft_pr() {
  item scratch open '.type = "pr" | .draft = true | .author = "reweavers-studio" | .labels = ["ready-for-human"]'
  json='.kinds[0].total == 1 and .total == 1'
}
case_questions_issue() {
  item scratch open '.labels = ["needs-info", "bug"]'
  json='(.kinds[] | select(.id == "questions") | .total) == 1'
}
case_questions_on_pr_not_counted() {
  item scratch open '.type = "pr" | .labels = ["needs-info"]'
  json='.total == 0'
}

case_awaiting_review_with_oldest() {
  item scratch open '.type = "pr" | .author = "reweavers-studio" | .created = "2026-12-01T05:00:00Z"'
  item scratch open '.type = "pr" | .author = "reweavers-studio" | .created = "2026-12-08T05:00:00Z"'
  expected="author%3Aapp%2Freweavers-studio), oldest 8 days | 2 |"
}
case_awaiting_review_skips_drafts_and_the_humans() {
  item scratch open '.type = "pr" | .author = "reweavers-studio" | .draft = true'
  item scratch open '.type = "pr" | .author = "yarrow"'
  json='.total == 0'
}

case_stale_claim() {
  item scratch open '.labels = ["agent-working"]'
  json='(.kinds[] | select(.id == "stale_claims") | .repos[0].items[0].url) == "https://github.com/Reweavers/scratch/issues/7"'
}
case_stale_claim_with_run_in_progress() {
  item scratch open '.labels = ["agent-working"]'
  found '(.repos[1].issue_runs) = 1'
  json='.total == 0'
}

case_failure_latest() {
  item scratch open '.type = "pr" | .last_comment = {author: "reweavers-studio[bot]", body: "<!-- studio:failure -->\n**Review failed.**"}'
  json='(.kinds[] | select(.id == "failures") | .total) == 1'
}
case_failure_followed_up() {
  item scratch open '.last_comment = {author: "yarrow", body: "Re-ran it."}'
  json='.total == 0'
}
case_failure_app_comment_without_marker() {
  item scratch open '.last_comment = {author: "reweavers-studio[bot]", body: "Upgrade PR opened."}'
  json='.total == 0'
}
case_failure_marker_not_by_app() {
  item scratch open '.last_comment = {author: "yarrow", body: "<!-- studio:failure --> quoted"}'
  json='.total == 0'
}
# GraphQL names the app by its slug, REST as `<slug>[bot]`.
case_failure_app_login_forms() {
  item scratch open '.last_comment = {author: "reweavers-studio", body: "<!-- studio:failure -->"}'
  item studio open '.last_comment = {author: "Reweavers-Studio[bot]", body: "<!-- studio:failure -->"}'
  json='(.kinds[] | select(.id == "failures") | .total) == 2'
}

case_failed_scheduled_this_week() {
  item studio scheduled_failures '{url: "https://github.com/Reweavers/studio/actions/runs/1", title: "loose ends", created: "2026-12-02T06:01:00Z"}'
  expected="| Failed runs with nowhere to comment | [1]($STUDIO/actions?query=event%3Aschedule%20is%3Afailure) | – | 1 |"
}
case_failed_scheduled_older_not_counted() {
  item studio scheduled_failures '{url: "https://github.com/Reweavers/studio/actions/runs/1", title: "loose ends", created: "2026-12-02T05:59:00Z"}'
  json='.total == 0'
}

# The sharpen PR: the studio app's, from studio/sharpen, open more than 7 days.
case_sharpen_held_over_7_days() {
  item studio open '.type = "pr" | .author = "reweavers-studio" | .head = "studio/sharpen"
    | .url = "https://github.com/Reweavers/studio/pull/80" | .created = "2026-12-01T05:59:00Z"'
  expected="| Sharpen held | [1]($STUDIO/pulls?q=is%3Apr%20is%3Aopen%20head%3Astudio%2Fsharpen), open 8 days | – | 1 |"
}
case_sharpen_open_7_days_not_counted() {
  item studio open '.type = "pr" | .author = "reweavers-studio" | .head = "studio/sharpen" | .created = "2026-12-02T06:00:00Z"'
  json='(.kinds[] | select(.id == "sharpen_held") | .total) == 0'
}
case_sharpen_other_branch_not_counted() {
  item studio open '.type = "pr" | .author = "reweavers-studio" | .head = "studio/upgrade" | .created = "2026-12-01T05:00:00Z"'
  item studio open '.type = "pr" | .author = "yarrow" | .head = "studio/sharpen" | .created = "2026-12-01T05:00:00Z"'
  json='(.kinds[] | select(.id == "sharpen_held") | .total) == 0'
}

case_schedule_off_for_inactivity() {
  item studio workflows '{name: "loose ends clock", url: "https://github.com/Reweavers/studio/actions/workflows/clock-loose-ends.yml", state: "disabled_inactivity"}'
  expected='- studio: [loose ends clock](https://github.com/Reweavers/studio/actions/workflows/clock-loose-ends.yml)'
}
case_schedule_off_by_hand_not_counted() {
  item studio workflows '{name: "a", url: "u", state: "disabled_manually"}'
  item studio workflows '{name: "b", url: "u", state: "active"}'
  json='.total == 0'
}

case_behind_template() {
  found '.repos[1].behind = {since: "2026-11-29T07:00:00Z"}'
  expected='head%3Astudio%2Fupgrade), 9 days behind | 1 |'
}
case_behind_template_stamp_unknown() {
  found '.repos[1].behind = {since: null}'
  expected='stamp names no commit on main'
}

case_alerts_per_project() {
  item studio alerts '{url: "https://github.com/Reweavers/studio/security/dependabot/1", title: "happy-dom", created: "2026-12-01T00:00:00Z"}'
  item scratch alerts '{url: "https://github.com/Reweavers/scratch/security/dependabot/1", title: "a", created: "2026-12-01T00:00:00Z"}'
  item scratch alerts '{url: "https://github.com/Reweavers/scratch/security/dependabot/2", title: "b", created: "2026-12-01T00:00:00Z"}'
  expected="| Security alerts | [1]($STUDIO/security/dependabot) | [2]($SCRATCH/security/dependabot) | 3 |"
}

# From 30 days before the expiry date: the 9th to the 8th of next month.
case_renewal_at_30_days() {
  expires='2027-01-08'
  expected='| Renewals due | [1](https://github.com/Reweavers/studio/blob/main/docs/org-secrets-and-variables.md#renewing-the-claude-token), 30 days left | – | 1 |'
}
case_renewal_at_31_days_not_counted() {
  expires='2027-01-09'
  json='.total == 0'
}
case_renewal_expired() {
  expires='2026-12-07'
  expected='CLAUDE\_CODE\_OAUTH\_TOKEN expired 2 days ago, on 2026-12-07'
}
case_renewal_unset() {
  expires=''
  expected='has no expiry date: set CLAUDE\_CODE\_OAUTH\_TOKEN\_EXPIRES'
}

case_monday_comment() {
  now="$MONDAY"
  item scratch open '.labels = ["needs-info"]'
  comment=yes
  expected_comment='@yarrow **1 loose end** this week, with no earlier week to compare.'
}
case_monday_comment_change() {
  now="$MONDAY"
  previous 3 2026-12-07
  item scratch open '.labels = ["ready-for-human"]'
  comment=yes
  expected_comment='**1 loose end** this week, down 2 since the week of 2026-12-07. Each one is in the issue above.

| Loose end | Now | Change |
| --- | ---: | ---: |
| Waiting on the human | 1 | −2 |'
}
case_monday_already_commented() {
  now="$MONDAY" commented='2026-12-14T00:00:00Z'
  item scratch open '.labels = ["needs-info"]'
}
case_monday_commented_last_week() {
  now="$MONDAY" commented='2026-12-13T23:59:59Z'
  item scratch open '.labels = ["needs-info"]'
  comment=yes
}
case_monday_all_zero_no_comment() {
  now="$MONDAY"
  previous 3 2026-12-07
}
case_not_monday_no_comment() {
  item scratch open '.labels = ["needs-info"]'
}

# A Wednesday keeps Monday's totals as this week's, and last week's as they
# were, so a dispatch mid-week can't move the baseline.
case_week_kept_through_the_week() {
  previous 5 2026-11-30 4 2026-12-07
  json='.weeks.this == {of: "2026-12-07", totals: {all: 4, waiting: 4}} and .weeks.last.of == "2026-11-30"'
}
# The week's first run makes the week before's first totals last week's.
case_week_moves_on_a_new_week() {
  now="$MONDAY"
  previous 5 2026-11-30 4 2026-12-07
  item scratch open '.labels = ["needs-info"]'
  comment=yes
  expected_comment='down 3 since the week of 2026-12-07'
  json='.weeks.this.of == "2026-12-14" and .weeks.this.totals.all == 1 and .weeks.last.totals.all == 4'
}
case_previous_body_unreadable() {
  printf 'Edited by hand.\n\n```json\n{ not json\n```\n' >"$work/previous.md"
  json='.weeks.this.of == "2026-12-07" and .weeks.last == null'
}

case_title_defused() {
  item scratch open '.labels = ["ready-for-human"] | .title = "Fix <b>it</b> for @someone | [x](y)"'
  expected='- scratch: [Fix &lt;b>it&lt;/b> for @​someone \| \[x\](y)](https://github.com/Reweavers/scratch/issues/7)'
  # The JSON block keeps the title as it is, inside a code block, where
  # nothing renders and a newline can't end the block.
  unexpected='[Fix <b>'
}
case_json_lists_each() {
  item scratch open '.labels = ["ready-for-human"]'
  json='.kinds[0].repos == [{name: "scratch", count: 1,
    search: "https://github.com/Reweavers/scratch/issues?q=is%3Aopen%20label%3Aready-for-human",
    items: [{url: "https://github.com/Reweavers/scratch/issues/7", title: "A loose end"}]}]'
}

case_refuse_missing_field() {
  found 'del(.repos[1].alerts)'
  refuse=yes
  expected='scratch: the found file has no alerts'
}
case_refuse_bad_now() {
  now='2026-12-09'
  refuse=yes
  expected='--now must be'
}

# ── Run ────────────────────────────────────────────────────────────────────

if (($# > 0)); then cases=("$@"); fi

indent() { sed "s/^/       /"; }

wrong=0
for name in "${cases[@]}"; do
  cat >"$work/found.json" <<'EOF'
{ "org": "Reweavers", "studio": "studio",
  "repos": [
    { "name": "studio", "project": false, "open": [], "workflows": [],
      "scheduled_failures": [], "alerts": [] },
    { "name": "scratch", "project": true, "open": [], "workflows": [],
      "scheduled_failures": [], "alerts": [], "issue_runs": 0, "behind": null }
  ] }
EOF
  rm -f "$work/previous.md" "$work/body.md" "$work/comment.md"
  touch "$work/previous.md"
  now="$WEDNESDAY" expires='2027-12-01' commented='' human='yarrow'
  expected='' unexpected='' comment=no expected_comment='' json='true' refuse=''
  "case_$name"

  problems=()
  status=0
  output="$(bash "$tally" --found "$work/found.json" --app "$APP" --human "$human" \
    --expires "$expires" --now "$now" --previous "$work/previous.md" --app-commented "$commented" \
    --body "$work/body.md" --comment "$work/comment.md" 2>&1)" || status=$?

  if [[ -n "$refuse" ]]; then
    if ((status == 0)); then
      problems+=("the tally accepted it")
    elif [[ -n "$expected" && "$output" != *"$expected"* ]]; then
      problems+=("it refused, but without: $expected"$'\n'"$output")
    fi
  elif ((status != 0)); then
    problems+=("the tally broke (exit $status):"$'\n'"$output")
  else
    body="$(cat "$work/body.md")"
    [[ -z "$expected" || "$body" == *"$expected"* ]] || problems+=("the body lacks: $expected")
    [[ -z "$unexpected" || "$body" != *"$unexpected"* ]] || problems+=("the body holds: $unexpected")
    block="$(awk '/^```json$/ { f = 1; next } f && /^```$/ { exit } f' "$work/body.md")"
    jq -e "$json" >/dev/null 2>&1 <<<"$block" || problems+=("its JSON block fails: $json")
    if [[ "$comment" == yes ]]; then
      [[ "$output" == *"comment=yes"* && -s "$work/comment.md" ]] || problems+=("no comment, though one is due")
      [[ -z "$expected_comment" || "$(cat "$work/comment.md" 2>/dev/null)" == *"$expected_comment"* ]] ||
        problems+=("the comment lacks: $expected_comment")
    else
      [[ "$output" == *"comment=no"* && ! -e "$work/comment.md" ]] || problems+=("a comment, though none is due")
    fi
  fi

  if ((${#problems[@]} == 0)); then
    echo "ok     $name"
  else
    echo "WRONG  $name:"
    printf '%s\n' "${problems[@]}" | indent
    if [[ -s "$work/body.md" ]]; then echo "       body, up to its JSON:"; sed '/^<details>/q' "$work/body.md" | indent | indent; fi
    wrong=1
  fi
done

exit $wrong
