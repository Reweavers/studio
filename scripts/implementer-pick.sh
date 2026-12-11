#!/usr/bin/env bash
#
# Which ticket the implementer takes next: the decision its pick job makes,
# model-free, before it claims anything or any model starts.
#
# Usage:
#   scripts/implementer-pick.sh --event issues|pull_request|repository_dispatch|workflow_dispatch \
#     --actor LOGIN --rerun-by LOGIN --human LOGIN --app LOGIN \
#     --paused VALUE --issues FILE --prs FILE
#
# --event is the run's event: issues for the human applying
# `ready-for-agent`, pull_request for an agent PR merged or closed,
# repository_dispatch for the run a finished one sends, workflow_dispatch
# for one by hand. --actor is the event's actor, --rerun-by whoever started this
# attempt. --paused is the organisation variable STUDIO_PAUSED, empty when
# unset.
#
# --issues is a JSON list of the project's open issues labelled
# `ready-for-agent`, each {number, title, created}; --prs a JSON list of its
# open PRs, each {number, author, closes: [issue numbers]}. An author is a
# login as REST gives an app (`slug[bot]`) or GraphQL does (`slug`).
#
# Rules, in order:
#   1. The actor check. Applying `ready-for-agent` counts only from the
#      human: who may apply it is a dial, starting at the human only. Any
#      other event counts from the human or the studio app, and a re-run
#      only by them. Otherwise skip. With --human or --app empty, nobody is
#      that one. Logins compare without case, as GitHub's do.
#   2. STUDIO_PAUSED set: skip.
#   3. An agent PR merged or closed: relay, while any issue is labelled.
#      The run sends the `implementer` repository dispatch and builds
#      nothing itself, so no model runs on a pull_request event: there the
#      Claude Code action denies pnpm, node and the like, because it can't
#      confirm that the PR's author, the studio app, has write access.
#      Nothing labelled: skip.
#   4. The cap: with CAP open agent PRs (the studio app's, whichever task
#      opened them), skip, and the tickets keep their labels.
#   5. The oldest labelled issue, by when it was opened, that no open PR
#      closes. None left: skip.
#
# Prints, for $GITHUB_OUTPUT:
#   decision=take|relay|skip
#   reason=<one line, for the run's log>
# and on take:
#   issue=<number>
#   title=<the issue's title>
#   branch=studio/<number>-<slug of the title>

set -euo pipefail

# Open agent PRs per project: a dial, starting at 1.
CAP=1

die() { printf 'error: %s\n' "$1" >&2; exit 1; }

event="" actor="" rerun_by="" human="" app="" paused="" issues="" prs=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --event) event="$2" ;;
    --actor) actor="$2" ;;
    --rerun-by) rerun_by="$2" ;;
    --human) human="$2" ;;
    --app) app="$2" ;;
    --paused) paused="$2" ;;
    --issues) issues="$2" ;;
    --prs) prs="$2" ;;
    *) die "unknown argument: $1" ;;
  esac
  shift 2 || die "$1 needs a value"
done
[[ -f "$issues" && -f "$prs" ]] || die "usage: see the comment at the top of $0"
jq -e 'type == "array"' "$issues" >/dev/null 2>&1 || die "--issues isn't a JSON list"
jq -e 'type == "array"' "$prs" >/dev/null 2>&1 || die "--prs isn't a JSON list"

skip() {
  echo "decision=skip"
  echo "reason=$1"
  exit 0
}

# A login, as GraphQL gives an app (`slug`) or REST does (`slug[bot]`), in
# lower case: GitHub logins ignore case.
bare() { tr '[:upper:]' '[:lower:]' <<<"${1%\[bot\]}"; }
# is LOGIN WHO: LOGIN is WHO's login, and WHO's login is set.
is() { [[ -n "$2" && "$(bare "$1")" == "$(bare "$2")" ]]; }
studio() { is "$1" "$human" || is "$1" "$app"; }

# The actor check.
case "$event" in
  issues)
    if ! is "$actor" "$human" || ! studio "$rerun_by"; then
      skip "Only the human's ready-for-agent starts the implementer, not ${actor:-nobody}'s (run by ${rerun_by:-nobody})."
    fi ;;
  pull_request | repository_dispatch | workflow_dispatch)
    if ! studio "$actor" || ! studio "$rerun_by"; then
      skip "${actor:-nobody} (run by ${rerun_by:-nobody}) is neither the human nor the studio app."
    fi ;;
  *) skip "The implementer doesn't start on a ${event:-missing} event." ;;
esac

[[ -z "$paused" ]] || skip "STUDIO_PAUSED is set: the human has taken the subscription's limits back."

if [[ "$event" == pull_request ]]; then
  [[ "$(jq length "$issues")" -gt 0 ]] || skip "No issue is labelled ready-for-agent."
  echo "decision=relay"
  echo "reason=An agent PR merged or closed: dispatches the next run, which builds under its own event."
  exit 0
fi

agent_prs="$(jq --arg app "$(bare "$app")" '
  map(select($app != "" and ((.author // "") | ascii_downcase | sub("\\[bot\\]$"; "")) == $app)) | length' "$prs")"
if ((agent_prs >= CAP)); then
  skip "$agent_prs open agent PRs, at the cap of $CAP: the tickets keep their labels until one merges or closes."
fi

picked="$(jq -c --slurpfile prs "$prs" '
  ([$prs[0][].closes[]] | unique) as $closed
  | map(select(.number as $n | $closed | index($n) | not))
  | sort_by(.created, .number) | first // empty' "$issues")"
[[ -n "$picked" ]] || skip "No issue labelled ready-for-agent is left that no open PR closes."

number="$(jq -r .number <<<"$picked")"
title="$(jq -r '.title | gsub("\\s+"; " ") | sub("^ "; "") | sub(" $"; "")' <<<"$picked")"
# The title as a branch name: lower case letters and digits, joined by
# single hyphens, at most 40 characters, cut between words where it can be.
slug="$(jq -r '.title | ascii_downcase | gsub("[^a-z0-9]+"; "-") | sub("^-+"; "")
  | if length <= 40 then . else (.[0:41] | sub("-?[a-z0-9]*$"; "")) as $words
      | if $words == "" then .[0:40] else $words end end
  | sub("-+$"; "")' <<<"$picked")"
branch="studio/$number${slug:+-$slug}"

echo "decision=take"
echo "reason=Takes #$number, the oldest issue labelled ready-for-agent that no open PR closes."
echo "issue=$number"
echo "title=$title"
echo "branch=$branch"
