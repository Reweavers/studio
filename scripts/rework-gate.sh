#!/usr/bin/env bash
#
# Whether rework runs on an agent PR after its review: the decision the
# rework job makes, model-free, before any model starts.
#
# Usage:
#   scripts/rework-gate.sh --actor LOGIN --rerun-by LOGIN --human LOGIN --app LOGIN \
#     --paused VALUE --pr FILE --event-head SHA --commits FILE \
#     --review CONCLUSION --handovers N
#
# --actor is the pull_request event's actor, --rerun-by whoever started this
# attempt. --paused is the organisation variable STUDIO_PAUSED, empty when
# unset. --pr is the PR as it is now, read at the start of the run:
# {author, branch, head, labels: [names]}. --event-head is the head commit
# the event named, the one this run's checks and review judged. --commits
# is the PR's commits, oldest first, each {sha, author, committer,
# message}, a login as REST gives it, empty when GitHub links none.
# --review is the conclusion of the studio app's `automated review` check
# run on that head (failure, success, neutral, or missing). --handovers is
# how many times rework has handed this PR to the human at the cap: the
# studio app's comments that carry `<!-- studio:rework-cap -->`.
#
# Rules, in order:
#   1. The actor check: the actor and whoever re-ran the run are the human
#      or the studio app. Otherwise skip. Logins compare without case.
#   2. STUDIO_PAUSED set: skip.
#   3. Only an agent PR: the studio app's, on a `studio/` branch. Never an
#      adoption PR (`studio/adopt-*`) or an upgrade PR (`studio/upgrade`),
#      which counts as one. Otherwise skip.
#   4. The head moved since the event: skip, and the newer push's run
#      decides.
#   5. `automated review` didn't fail on the head: skip.
#   6. Labelled `ready-for-human`: skip.
#   7. The human pushed: any commit whose author or committer isn't the
#      studio app stops rework on the PR for good. Skip.
#   8. The cap: CAP rounds, counted from the commits carrying a
#      `Studio-Rework: <n>` trailer, and CAP more for each hand-over, since
#      removing `ready-for-human` re-arms it. At the cap: hand-over, which
#      labels the PR `ready-for-human` and comments the findings that still
#      stand. Otherwise run.
#
# Prints, for $GITHUB_OUTPUT:
#   decision=run|skip|hand-over
#   reason=<one line, for the run's log and any comment>
#   rounds=<rework rounds so far>   (on run and hand-over)
#   round=<this round's n>          (on run)

set -euo pipefail

# Rework rounds before the human: a dial, starting at 3.
CAP=3

die() { printf 'error: %s\n' "$1" >&2; exit 1; }

actor="" rerun_by="" human="" app="" paused="" pr="" event_head="" commits="" review="" handovers=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --actor) actor="$2" ;;
    --rerun-by) rerun_by="$2" ;;
    --human) human="$2" ;;
    --app) app="$2" ;;
    --paused) paused="$2" ;;
    --pr) pr="$2" ;;
    --event-head) event_head="$2" ;;
    --commits) commits="$2" ;;
    --review) review="$2" ;;
    --handovers) handovers="$2" ;;
    *) die "unknown argument: $1" ;;
  esac
  shift 2 || die "$1 needs a value"
done
[[ -f "$pr" && -f "$commits" && -n "$event_head" ]] || die "usage: see the comment at the top of $0"
jq -e 'type == "object" and (.labels | type == "array")' "$pr" >/dev/null 2>&1 || die "--pr isn't a PR"
jq -e 'type == "array"' "$commits" >/dev/null 2>&1 || die "--commits isn't a JSON list"
[[ "$handovers" =~ ^[0-9]+$ ]] || die "--handovers takes a count, not '$handovers'"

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

if ! studio "$actor" || ! studio "$rerun_by"; then
  skip "${actor:-nobody} (run by ${rerun_by:-nobody}) is neither the human nor the studio app."
fi

[[ -z "$paused" ]] || skip "STUDIO_PAUSED is set: the human has taken the subscription's limits back."

author="$(jq -r '.author // ""' "$pr")"
branch="$(jq -r '.branch // ""' "$pr")"
is "$author" "$app" && [[ "$branch" == studio/* ]] ||
  skip "Not an agent PR: only the studio app's PRs on a studio/ branch get rework."
[[ "$branch" != studio/adopt-* && "$branch" != studio/upgrade ]] ||
  skip "An adoption or upgrade PR: rework never runs on one."

head="$(jq -r '.head // ""' "$pr")"
[[ "$head" == "$event_head" ]] ||
  skip "The PR's head moved from $event_head to $head since the event: the newer push's run decides."

[[ "$review" == failure ]] || skip "automated review is ${review:-missing} on $head, not failed: nothing to rework."

jq -e '.labels | index("ready-for-human")' "$pr" >/dev/null &&
  skip "Labelled ready-for-human: the PR waits for the human. Removing the label lets rework run again."

pushed="$(jq -r --arg app "$(bare "$app")" '
  def bare: ascii_downcase | sub("\\[bot\\]$"; "");
  [.[] | select(((.author // "") | bare) != $app or ((.committer // "") | bare) != $app) | .sha] | first // empty' "$commits")"
[[ -z "$pushed" ]] || skip "Commit $pushed isn't the studio app's: once the human pushes to an agent PR, rework stops on it for good."

rounds="$(jq '[.[] | select(.message // "" | split("\n") | any(test("^Studio-Rework: [0-9]+\\s*$")))] | length' "$commits")"
limit=$((CAP * (handovers + 1)))
if ((rounds >= limit)); then
  echo "decision=hand-over"
  echo "reason=$rounds rework rounds, at the cap of $CAP since the last re-arm: the PR goes to the human."
  echo "rounds=$rounds"
  exit 0
fi

echo "decision=run"
echo "reason=automated review failed on $head: rework round $((rounds + 1))."
echo "rounds=$rounds"
echo "round=$((rounds + 1))"
