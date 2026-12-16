#!/usr/bin/env bash
#
# Proves that rework's model-free steps do what they must, run locally with
# no model and no GitHub. It misses the model's fix, concurrency, and
# everything the live agent PR on `scratch` shows.
#
# - The gate, scripts/rework-gate.sh: a case `gate_*` gives the event's
#   actors, STUDIO_PAUSED, the PR (author, branch, head, labels), the head
#   the event named, the PR's commits, the `automated review` conclusion
#   and the cap hand-overs so far, and the decision must be $decision (run,
#   skip or hand-over); on `run`, the round must be $round if set. The
#   output must contain $expected, if set.
# - The posting step's guard, scripts/rework-guard.sh: each case
#   crafts a commit on a project repo: a case `allow_*` the guard must pass,
#   and a case `refuse_*` it must refuse, with $expected in the output.
#
# Usage: scripts/rework-faults.sh [case ...]   (default: every case)

set -euo pipefail

studio_root="$(cd "$(dirname "$0")/.." && pwd)"
gate_script="$studio_root/scripts/rework-gate.sh"
guard_script="$studio_root/scripts/rework-guard.sh"
work="$(mktemp -d "${TMPDIR:-/tmp}/rework-faults.XXXXXX")"
trap 'rm -rf "$work"' EXIT

cases=(
  gate_failed_review_runs gate_human_actor_runs gate_outsider_skipped gate_rerun_by_outsider_skipped
  gate_unset_human_and_app_skipped gate_login_case_ignored gate_paused_skipped
  gate_humans_pr_skipped gate_non_studio_branch_skipped gate_adoption_pr_skipped gate_upgrade_pr_skipped
  gate_head_moved_skipped gate_review_passed_skipped gate_review_neutral_skipped gate_review_missing_skipped
  gate_ready_for_human_skipped gate_other_label_runs
  gate_human_commit_stops gate_human_committer_stops gate_unlinked_author_stops gate_human_push_stops_after_rework
  gate_rounds_counted_from_trailers gate_trailer_only_as_its_own_line gate_at_cap_handed_over
  gate_rearmed_after_handover gate_rearmed_cap_handed_over_again gate_bad_handovers_refused
  allow_code_fix allow_listing_removed allow_exemption_reason_edited allow_exemption_removed
  allow_project_worker_tests
  refuse_exception_line_added refuse_new_exception_list refuse_listing_moved_to_another_check
  refuse_exemption_added refuse_exemption_renamed refuse_workflow_changed refuse_check_script_changed refuse_check_config_changed
  refuse_names_every_breach
)

HUMAN='yarrow'
APP='reweavers-studio[bot]'
HEAD_SHA='1111111111111111111111111111111111111111'
MOVED_SHA='2222222222222222222222222222222222222222'

indent() { sed 's/^/       /'; }

# ── Gate cases ─────────────────────────────────────────────────────────────
# Each starts from the run of the studio app's push to its agent PR
# studio/4-add-a-score-table, not paused, whose review failed on the head
# the event named, with no label, one implementer commit and no hand-over,
# and changes what it needs with these helpers.

# commit AUTHOR [COMMITTER] [MESSAGE]: a commit on the PR, after the others.
commit() {
  commits="$(jq -c --arg author "$1" --arg committer "${2:-$1}" --arg message "${3:-Add a score table}" \
    '. + [{sha: "c\(length)", author: $author, committer: $committer, message: $message}]' <<<"$commits")"
}
# rework N: N rework commits by the studio app, rounds 1 to N.
rework() {
  local i
  for ((i = 1; i <= $1; i++)); do
    commit "$APP" "$APP" "Rework round $i"$'\n\n'"Studio-Rework: $i"
  done
}

case_gate_failed_review_runs() { decision=run round=1; }

# The actor check: the studio app's push, or the human's re-run, counts;
# nobody else's.
case_gate_human_actor_runs() { actor="$HUMAN" rerun_by="$HUMAN" decision=run; }
case_gate_outsider_skipped() { actor=mallory decision=skip expected='neither the human nor the studio app'; }
case_gate_rerun_by_outsider_skipped() { rerun_by=mallory decision=skip; }
case_gate_unset_human_and_app_skipped() { actor="$HUMAN" rerun_by="$HUMAN" human='' decision=skip; }
case_gate_login_case_ignored() { actor='Reweavers-Studio[bot]' rerun_by='YARROW' decision=run; }

case_gate_paused_skipped() { paused=yes decision=skip expected='STUDIO_PAUSED'; }

# Only agent PRs, and never an adoption or upgrade PR.
case_gate_humans_pr_skipped() { author="$HUMAN" decision=skip expected='Not an agent PR'; }
case_gate_non_studio_branch_skipped() { branch=add-a-score-table decision=skip expected='Not an agent PR'; }
case_gate_adoption_pr_skipped() { branch=studio/adopt-no-barrel-files decision=skip expected='adoption'; }
case_gate_upgrade_pr_skipped() { branch=studio/upgrade decision=skip expected='adoption'; }

# A push since the event: the newer run decides, and this one refuses.
case_gate_head_moved_skipped() { head="$MOVED_SHA" decision=skip expected='moved'; }

case_gate_review_passed_skipped() { review=success decision=skip; }
case_gate_review_neutral_skipped() { review=neutral decision=skip; }
case_gate_review_missing_skipped() { review='' decision=skip; }

case_gate_ready_for_human_skipped() { labels=(enhancement ready-for-human) decision=skip expected='ready-for-human'; }
case_gate_other_label_runs() { labels=(enhancement) decision=run; }

# The human's push stops rework for good: their own commit, a rebase that
# makes them the committer, or a commit GitHub links to nobody.
case_gate_human_commit_stops() { commit "$HUMAN"; decision=skip expected='for good'; }
case_gate_human_committer_stops() { commits='[]'; commit "$APP" "$HUMAN"; decision=skip expected='for good'; }
case_gate_unlinked_author_stops() { commit ''; decision=skip expected='for good'; }
case_gate_human_push_stops_after_rework() {
  commit "$HUMAN"
  rework 1
  decision=skip expected='for good'
}

# The cap: rounds counted from the trailers; 3, then 3 more for each
# hand-over the human re-armed by removing the label.
case_gate_rounds_counted_from_trailers() { rework 2; decision=run round=3; }
case_gate_trailer_only_as_its_own_line() {
  commit "$APP" "$APP" 'Mentions Studio-Rework: 1 in passing'
  decision=run round=1
}
case_gate_at_cap_handed_over() { rework 3; decision=hand-over expected='cap'; }
case_gate_rearmed_after_handover() { rework 3; handovers=1 decision=run round=4; }
case_gate_rearmed_cap_handed_over_again() { rework 6; handovers=1 decision=hand-over; }
case_gate_bad_handovers_refused() { handovers=many decision=refused; }

run_gate_case() {
  local name="$1" status=0 output got
  jq -cn --arg author "$author" --arg branch "$branch" --arg head "$head" --args \
    '{author: $author, branch: $branch, head: $head, labels: $ARGS.positional}' ${labels[@]+"${labels[@]}"} >"$work/pr.json"
  printf '%s\n' "$commits" >"$work/commits.json"
  output="$(bash "$gate_script" --actor "$actor" --rerun-by "$rerun_by" \
    --human "$human" --app "$APP" --paused "$paused" \
    --pr "$work/pr.json" --event-head "$event_head" --commits "$work/commits.json" \
    --review "$review" --handovers "$handovers" 2>&1)" || status=$?
  # A case whose $decision is `refused` wants the gate to exit non-zero.
  if [[ "$decision" == refused ]]; then
    if ((status == 0)); then
      echo "WRONG  $name: decided on inputs it must refuse:"; indent <<<"$output"; return 1
    fi
    echo "ok     $name"
    return 0
  fi
  got="$(sed -n 's/^decision=//p' <<<"$output" | head -n 1)"
  if ((status != 0)) || [[ "$got" != "$decision" ]]; then
    echo "WRONG  $name: exit $status, decision '$got', not '$decision':"; indent <<<"$output"; return 1
  fi
  got="$(sed -n 's/^round=//p' <<<"$output")"
  if [[ -n "$round" && "$got" != "$round" ]]; then
    echo "WRONG  $name: round '$got', not '$round':"; indent <<<"$output"; return 1
  fi
  if [[ -n "$expected" && "$output" != *"$expected"* ]]; then
    echo "WRONG  $name: the output doesn't contain '$expected':"; indent <<<"$output"; return 1
  fi
  echo "ok     $name"
}

# ── Guard cases ────────────────────────────────────────────────────────────
# Each starts from a project at the PR's head, where oxlint's exception list
# holds src/old.ts and the project is exempt from the Worker test, and
# makes the rework commit with these helpers.

project="$work/project"

# change PATH CONTENT: write PATH in the rework commit, CONTENT as given.
change() { mkdir -p "$project/$(dirname "$1")" && printf '%s' "$2" >"$project/$1"; }
# drop PATH: delete PATH in the rework commit.
drop() { rm "$project/$1"; }

case_allow_code_fix() { change src/score.ts 'export const score = 2;'$'\n'; }
case_allow_listing_removed() {
  change src/old.ts 'export const old = 2;'$'\n'
  change checks/exceptions/oxlint.txt ''
}
case_allow_exemption_reason_edited() {
  change checks/exemptions/worker.md 'No Worker yet: the app is static until the API lands.'$'\n'
}
case_allow_exemption_removed() { drop checks/exemptions/worker.md; }

case_refuse_exception_line_added() {
  change checks/exceptions/oxlint.txt 'src/old.ts'$'\n''src/score.ts'$'\n'
  expected="src/score.ts: added to oxlint's exception list"
}
case_refuse_new_exception_list() {
  change checks/exceptions/format.txt 'src/score.ts'$'\n'
  expected="src/score.ts: added to format's exception list"
}
case_refuse_listing_moved_to_another_check() {
  change checks/exceptions/oxlint.txt ''
  change checks/exceptions/tsc.txt 'src/old.ts'$'\n'
  expected="src/old.ts: added to tsc's exception list"
}
case_refuse_exemption_added() {
  change checks/exemptions/unit.md 'Tests are slow.'$'\n'
  expected='checks/exemptions/unit.md: an exemption added'
}
case_refuse_exemption_renamed() {
  git -C "$project" mv checks/exemptions/worker.md checks/exemptions/unit.md
  expected='checks/exemptions/unit.md: an exemption added'
}
case_refuse_workflow_changed() {
  change .github/workflows/pr.yml 'name: pr'$'\n'
  expected='.github/workflows/pr.yml: a workflow'
}
# The project's own Worker tests are its own, beside the studio's.
case_allow_project_worker_tests() { change test/worker.project.ts 'export {};'$'\n'; }
# What the checks job's ratchet verdict fails after the push: no model's
# commit reaches it.
case_refuse_check_script_changed() {
  change scripts/check.sh 'exit 0'$'\n'
  expected='scripts/check.sh: studio-owned'
}
case_refuse_check_config_changed() {
  change tsconfig.json '{}'$'\n'
  expected='tsconfig.json: studio-owned'
}
case_refuse_names_every_breach() {
  change checks/exceptions/oxlint.txt 'src/old.ts'$'\n''src/a.ts'$'\n''src/b.ts'$'\n'
  change checks/exemptions/unit.md 'Tests are slow.'$'\n'
  expected='src/b.ts: added'
}

run_guard_case() {
  local name="$1" status=0 output
  rm -rf "$project"
  mkdir -p "$project"
  git -C "$project" init -q
  change checks/exceptions/oxlint.txt 'src/old.ts'$'\n'
  change checks/exemptions/worker.md 'No Worker yet.'$'\n'
  change src/score.ts 'export const score = 1;'$'\n'
  change src/old.ts 'export const old = 1;'$'\n'
  git -C "$project" add -A
  git -C "$project" -c user.name=t -c user.email=t@t commit -q -m head
  "case_$name"
  git -C "$project" add -A
  git -C "$project" -c user.name=t -c user.email=t@t commit -q -m rework
  output="$(cd "$project" && bash "$guard_script" --base HEAD^ --head HEAD 2>&1)" || status=$?
  if [[ "$name" == refuse_* ]]; then
    if ((status == 0)); then
      echo "WRONG  $name: passed a commit it must refuse:"; indent <<<"$output"; return 1
    elif [[ "$output" != *"$expected"* ]]; then
      echo "WRONG  $name: the output doesn't contain '$expected':"; indent <<<"$output"; return 1
    fi
  elif ((status != 0)); then
    echo "WRONG  $name: exit $status:"; indent <<<"$output"; return 1
  fi
  echo "ok     $name"
}

selected=("$@")
[[ ${#selected[@]} -eq 0 ]] && selected=("${cases[@]}")

wrong=0
for name in "${selected[@]}"; do
  expected="" decision="" round=""
  if [[ "$name" == gate_* ]]; then
    actor="$APP" rerun_by="$APP" human="$HUMAN" paused=""
    author="$APP" branch=studio/4-add-a-score-table head="$HEAD_SHA" event_head="$HEAD_SHA"
    labels=() review=failure handovers=0 commits='[]'
    commit "$APP"
    "case_$name"
    run_gate_case "$name" || wrong=1
    continue
  fi
  run_guard_case "$name" || wrong=1
done

exit $wrong
