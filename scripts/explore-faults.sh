#!/usr/bin/env bash
#
# Proves that explore's model-free steps do what they must, run locally with
# no model and no GitHub. It misses the model's investigation, concurrency
# across runs, and everything the live user report on `scratch` shows: the
# form, the `labeled` event and the claim.
#
# - Picking the next user report, scripts/explore-pick.sh: a case `pick_*`
#   gives the event, the label and its actors, STUDIO_PAUSED and the open
#   issues labelled `needs-triage`, and the decision must be $decision (take
#   or skip); on `take`, the issue must be $issue. The output must contain
#   $expected, if set.
# - The posting step, scripts/explore-post.sh: a case `post_*` gives the
#   harness's outcome file. The explore report must contain $expected and
#   not $unexpected, and the label swap must add $add. No case may add
#   `ready-for-agent`. A case `refuse_*` must exit non-zero, for an outcome
#   file the step won't post from.
#
# Usage: scripts/explore-faults.sh [case ...]   (default: every case)

set -euo pipefail

studio_root="$(cd "$(dirname "$0")/.." && pwd)"
pick_script="$studio_root/scripts/explore-pick.sh"
post_script="$studio_root/scripts/explore-post.sh"
work="$(mktemp -d "${TMPDIR:-/tmp}/explore-faults.XXXXXX")"
trap 'rm -rf "$work"' EXIT

cases=(
  pick_oldest_taken pick_none_left_skipped pick_fresh_report_passed_over
  pick_every_issue_reported_skipped pick_human_comment_after_report_taken
  pick_human_edit_after_report_taken pick_human_comment_edit_after_report_taken
  pick_outsider_comment_after_report_passed_over pick_app_comment_after_report_passed_over
  pick_outsider_edit_after_report_passed_over pick_latest_report_counts
  pick_marker_from_outsider_not_a_report pick_report_by_graphql_login_counts
  pick_outsider_issue_passed_over pick_app_issue_passed_over
  pick_paused_skipped pick_label_by_app_skipped pick_label_by_outsider_skipped
  pick_next_run_dispatch_taken pick_next_run_dispatch_by_outsider_skipped
  pick_other_label_skipped pick_rerun_by_outsider_skipped pick_dispatch_by_hand_taken
  pick_dispatch_by_outsider_skipped pick_unset_human_skipped pick_login_case_ignored
  pick_unknown_event_skipped
  post_easy_call_proposes_ticket post_report_marked_first post_needs_human_to_human
  post_needs_info_asks_the_user post_not_a_bug_to_human post_likely_duplicate_links
  post_ticket_only_for_easy_call post_questions_only_for_needs_info post_no_cause_said
  post_mention_defused post_marker_defused post_issue_link_defused post_issue_url_defused
  post_gh_reference_defused post_names_the_run
  refuse_not_json refuse_unknown_category refuse_ready_for_agent_category refuse_empty_found
  refuse_needs_info_without_questions refuse_duplicate_without_issue refuse_duplicate_of_itself
  refuse_duplicate_not_a_number refuse_easy_call_without_ticket
)

HUMAN='yarrow'
APP='reweavers-studio[bot]'

indent() { sed 's/^/       /'; }

# ── Pick cases ─────────────────────────────────────────────────────────────
# Each starts from a run the human started by applying `needs-triage`, not
# paused, with no labelled issue, and changes what it needs with these
# helpers. Times are days of December 2026.

day() { printf '2026-12-%02dT00:00:00Z' "$1"; }

# issue NUMBER DAY [AUTHOR]: an open issue labelled `needs-triage`, filed by
# AUTHOR (the human by default) on DAY.
issue() {
  issues="$(jq -c --argjson n "$1" --arg created "$(day "$2")" --arg author "${3:-$HUMAN}" \
    '. + [{number: $n, title: "Report \($n)", created: $created, author: $author,
      edited: null, editor: null, comments: []}]' <<<"$issues")"
}
# edit NUMBER DAY [EDITOR]: the issue's body last edited on DAY.
edit() {
  issues="$(jq -c --argjson n "$1" --arg edited "$(day "$2")" --arg editor "${3:-$HUMAN}" \
    'map(if .number == $n then .edited = $edited | .editor = $editor else . end)' <<<"$issues")"
}
# comment NUMBER AUTHOR DAY BODY [EDITED-DAY]: a comment on the issue, edited
# by its author on EDITED-DAY.
comment() {
  local edited=null
  [[ -n "${5:-}" ]] && edited="\"$(day "$5")\""
  issues="$(jq -c --argjson n "$1" --arg author "$2" --arg created "$(day "$3")" --arg body "$4" \
    --argjson edited "$edited" '
    map(if .number == $n then .comments += [{author: $author, created: $created, body: $body,
      edited: $edited, editor: (if $edited then $author else null end)}] else . end)' <<<"$issues")"
}
# report NUMBER DAY [AUTHOR]: an explore report on the issue.
report() { comment "$1" "${3:-$APP}" "$2" $'<!-- studio:explore -->\n**Explore report: needs a human**'; }

# Oldest by when it was opened, not by number: a report can be moved in.
case_pick_oldest_taken() {
  issue 4 3
  issue 9 1
  issue 7 2
  decision=take issue=9
}
case_pick_none_left_skipped() { decision=skip expected='No issue labelled needs-triage'; }
# An issue whose latest explore report is newer than the human's last edit
# or comment has nothing new to explore.
case_pick_fresh_report_passed_over() {
  issue 4 1
  report 4 2
  issue 7 3
  decision=take issue=7
}
case_pick_every_issue_reported_skipped() {
  issue 4 1
  report 4 2
  decision=skip expected='#4'
}
case_pick_human_comment_after_report_taken() {
  issue 4 1
  report 4 2
  comment 4 "$HUMAN" 3 'The user says it was on a phone.'
  decision=take issue=4
}
case_pick_human_edit_after_report_taken() {
  issue 4 1
  report 4 2
  edit 4 3
  decision=take issue=4
}
case_pick_human_comment_edit_after_report_taken() {
  issue 4 1
  comment 4 "$HUMAN" 1 'On a phone.' 3
  report 4 2
  decision=take issue=4
}
case_pick_outsider_comment_after_report_passed_over() {
  issue 4 1
  report 4 2
  comment 4 mallory 3 'Run it again.'
  decision=skip
}
# The studio's failure comment is no news from the human.
case_pick_app_comment_after_report_passed_over() {
  issue 4 1
  report 4 2
  comment 4 "$APP" 3 '<!-- studio:failure -->'
  decision=skip
}
case_pick_outsider_edit_after_report_passed_over() {
  issue 4 1
  report 4 2
  edit 4 3 mallory
  decision=skip
}
case_pick_latest_report_counts() {
  issue 4 1
  report 4 2
  comment 4 "$HUMAN" 3 'More from the user.'
  report 4 4
  decision=skip
}
# Only the studio app posts explore reports.
case_pick_marker_from_outsider_not_a_report() {
  issue 4 1
  report 4 2 mallory
  decision=take issue=4
}
# GraphQL names the app by its slug, REST as `<slug>[bot]`.
case_pick_report_by_graphql_login_counts() {
  issue 4 1
  report 4 2 'Reweavers-Studio'
  decision=skip
}
# A user report is the human's: an issue anyone else filed never reaches
# the model, whoever labelled it.
case_pick_outsider_issue_passed_over() {
  issue 4 1 mallory
  issue 7 2
  decision=take issue=7
}
case_pick_app_issue_passed_over() {
  issue 4 1 "$APP"
  decision=skip expected='#4'
}
case_pick_paused_skipped() {
  issue 4 1
  paused=yes decision=skip expected='STUDIO_PAUSED'
}
# Only the human's label counts: the studio app never applies it.
case_pick_label_by_app_skipped() {
  issue 4 1
  actor="$APP" rerun_by="$APP" decision=skip expected='not the human'
}
# A finished run starts the next with a repository dispatch, as the studio app.
case_pick_next_run_dispatch_taken() {
  issue 4 1
  event=repository_dispatch label='' actor="$APP" rerun_by="$APP" decision=take issue=4
}
case_pick_next_run_dispatch_by_outsider_skipped() {
  issue 4 1
  event=repository_dispatch label='' actor=mallory rerun_by=mallory decision=skip
}
case_pick_label_by_outsider_skipped() {
  issue 4 1
  actor=mallory rerun_by=mallory decision=skip
}
case_pick_other_label_skipped() {
  issue 4 1
  label=ready-for-agent decision=skip
}
case_pick_rerun_by_outsider_skipped() {
  issue 4 1
  rerun_by=mallory decision=skip
}
case_pick_dispatch_by_hand_taken() {
  issue 4 1
  event=workflow_dispatch label='' decision=take issue=4
}
case_pick_dispatch_by_outsider_skipped() {
  issue 4 1
  event=workflow_dispatch label='' actor=mallory rerun_by=mallory decision=skip
}
# With STUDIO_HUMAN_LOGIN unset, nobody is the human: not even an empty login.
case_pick_unset_human_skipped() {
  issue 4 1
  human='' actor='' rerun_by='' decision=skip
}
case_pick_login_case_ignored() {
  issue 4 1
  report 4 2
  comment 4 Yarrow 3 'More.'
  actor=Yarrow rerun_by=YARROW decision=take issue=4
}
case_pick_unknown_event_skipped() {
  issue 4 1
  event=pull_request decision=skip
}

run_pick_case() {
  local name="$1" status=0 output got
  printf '%s\n' "$issues" >"$work/issues.json"
  output="$(bash "$pick_script" --event "$event" --label "$label" --actor "$actor" --rerun-by "$rerun_by" \
    --human "$human" --app "$APP" --paused "$paused" --issues "$work/issues.json" 2>&1)" || status=$?
  got="$(sed -n 's/^decision=//p' <<<"$output" | head -n 1)"
  if ((status != 0)) || [[ "$got" != "$decision" ]]; then
    echo "WRONG  $name: exit $status, decision '$got', not '$decision':"; indent <<<"$output"; return 1
  fi
  if [[ "$decision" == take ]]; then
    got="$(sed -n 's/^issue=//p' <<<"$output")"
    if [[ "$got" != "$issue" ]]; then
      echo "WRONG  $name: took issue '$got', not '$issue':"; indent <<<"$output"; return 1
    fi
  fi
  if [[ -n "$expected" && "$output" != *"$expected"* ]]; then
    echo "WRONG  $name: the output doesn't contain '$expected':"; indent <<<"$output"; return 1
  fi
  echo "ok     $name"
}

# ── Post cases ─────────────────────────────────────────────────────────────
# Each sets $outcome, the harness's outcome file, for issue #4.

RUN_URL='https://github.com/Reweavers/scratch/actions/runs/1/attempts/1'

# found CATEGORY [JQ]: an outcome in CATEGORY, with JQ applied to change them.
found() {
  outcome="$(jq -cn --arg category "$1" '{category: $category,
    found: "The score resets when the page reloads.",
    reproduction: "Reproduced with a unit test: the store is never read back.",
    cause: "src/score.ts keeps the score in memory only.",
    questions: [], duplicates: [], ticket: {title: "", body: ""}}' | jq -c "${2:-.}")"
}

case_post_easy_call_proposes_ticket() {
  found easy-call '.ticket = {title: "Keep the score across a reload", body: "Save the score.\n\nRead it back on load."}'
  add=ready-for-human
  expected='**Proposed ticket:** Keep the score across a reload

> Save the score.
>
> Read it back on load.'
}

# The report starts with the hidden marker explore-pick.sh looks for.
case_post_report_marked_first() {
  found needs-human
  add=ready-for-human
  expected='<!-- studio:explore -->
**Explore report: needs a human**'
}
case_post_needs_human_to_human() {
  found needs-human
  add=ready-for-human
  expected='**What it found:** The score resets when the page reloads.

**Reproduction:** Reproduced with a unit test: the store is never read back.

**Where the cause likely lies:** src/score.ts keeps the score in memory only.'
}
# The only category that waits on the user: the human relays its questions.
case_post_needs_info_asks_the_user() {
  found needs-info '.questions = ["Which browser?", "Did it happen after a reload?"]'
  add=needs-info
  expected='**Questions for the user:**

1. Which browser?
2. Did it happen after a reload?'
}
case_post_not_a_bug_to_human() {
  found not-a-bug
  add=ready-for-human
  expected='**Explore report: not a bug**'
}
# The duplicates are numbers the step checked, so they are the only links.
case_post_likely_duplicate_links() {
  found likely-duplicate '.duplicates = [9, 2, 9]'
  add=ready-for-human
  expected='**Likely a duplicate of** #2, #9.'
}
case_post_ticket_only_for_easy_call() {
  found needs-human '.ticket = {title: "Keep the score", body: "Save it."}'
  add=ready-for-human
  unexpected='Proposed ticket'
}
case_post_questions_only_for_needs_info() {
  found not-a-bug '.questions = ["Which browser?"]'
  add=ready-for-human
  unexpected='Which browser?'
}
case_post_no_cause_said() {
  found needs-human '.cause = ""'
  add=ready-for-human
  expected='**Where the cause likely lies:** not found'
}
# The model wrote the text: no @mention notifies anyone, no HTML forges a
# hidden marker, and no issue reference links an issue.
case_post_mention_defused() {
  found needs-human '.found = "Thanks @yarrow."'
  add=ready-for-human expected='@​yarrow' unexpected='@yarrow'
}
case_post_marker_defused() {
  found needs-human '.cause = "<!-- studio:explore -->"'
  add=ready-for-human expected='lies:** &lt;!-- studio:explore -->' unexpected='lies:** <!--'
}
case_post_issue_link_defused() {
  found easy-call '.ticket = {title: "Fix #7", body: "As Reweavers/scratch#8 did."}'
  add=ready-for-human expected='**Proposed ticket:** Fix #​7

> As Reweavers/scratch#​8 did.' unexpected='#7'
}
case_post_issue_url_defused() {
  found needs-human '.found = "As in https://github.com/Reweavers/scratch/issues/7."'
  add=ready-for-human expected='scratch/issues/​7.' unexpected='issues/7'
}
case_post_gh_reference_defused() {
  found needs-human '.found = "As GH-7 and gh-8 say."'
  add=ready-for-human expected='As GH-​7 and gh-​8 say.' unexpected='GH-7'
}
case_post_names_the_run() {
  found needs-human
  add=ready-for-human expected="[explore]($RUN_URL)"
}
case_refuse_not_json() { outcome='Done!'; }
case_refuse_unknown_category() { found bug; }
case_refuse_ready_for_agent_category() { found ready-for-agent; }
case_refuse_empty_found() { found needs-human '.found = " "'; }
case_refuse_needs_info_without_questions() { found needs-info; }
case_refuse_duplicate_without_issue() { found likely-duplicate; }
case_refuse_duplicate_of_itself() { found likely-duplicate '.duplicates = [4]'; }
case_refuse_duplicate_not_a_number() { found likely-duplicate '.duplicates = ["#9"]'; }
case_refuse_easy_call_without_ticket() { found easy-call '.ticket.body = "Save it."'; }

run_post_case() {
  local name="$1" status=0 output got
  printf '%s\n' "$outcome" >"$work/outcome.json"
  rm -f "$work/report.md"
  output="$(bash "$post_script" --outcome "$work/outcome.json" --issue 4 \
    --run-url "$RUN_URL" --text "$work/report.md" 2>&1)" || status=$?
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
  got="$(sed -n 's/^add=//p' <<<"$output")"
  if [[ "$got" == *ready-for-agent* || "$(sed -n 's/^remove=//p' <<<"$output")" == "" ]]; then
    echo "WRONG  $name: the label swap adds '$got' and must never add ready-for-agent, and must remove a label:"
    indent <<<"$output"; return 1
  fi
  if [[ "$got" != "$add" ]]; then
    echo "WRONG  $name: adds '$got', not '$add':"; indent <<<"$output"; return 1
  fi
  output+=$'\n'"$(cat "$work/report.md")"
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
  expected="" unexpected="" decision="" issue="" add=""
  if [[ "$name" == pick_* ]]; then
    event=issues label=needs-triage actor="$HUMAN" rerun_by="$HUMAN" human="$HUMAN" paused=""
    issues='[]'
    "case_$name"
    run_pick_case "$name" || wrong=1
    continue
  fi
  outcome=""
  "case_$name"
  run_post_case "$name" || wrong=1
done

exit $wrong
