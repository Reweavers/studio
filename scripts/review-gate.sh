#!/usr/bin/env bash
#
# Whether automated review reviews this commit: the decision the harness job
# makes, model-free, before any model starts.
#
# Usage:
#   scripts/review-gate.sh --event pull_request|issue_comment \
#     --actor LOGIN --rerun-by LOGIN --human LOGIN --app LOGIN \
#     --draft true|false --head SHA --checks STATE --fork true|false \
#     --reports FILE --diff FILE
#
# --event is the run's event: pull_request for a push, issue_comment for
# the human's `/review`, which forces a review. --actor is the event's actor,
# --rerun-by whoever started this attempt. --reports lists the commits that
# already have a review report, one SHA per line. --diff is the diff review
# reads, from scripts/review-diff.sh. --fork says the PR's head is in
# another repo, or a deleted one. --checks is the state of the head's
# `checks / pnpm check`: success, failure, pending or missing. pr.yml's
# review runs only after its checks pass; a `/review` reruns none, so it
# reads the head's.
#
# Rules, in order:
#   1. The actor check: a `/review` counts only from the human; any other
#      event only from the human or the studio app, and a re-run only by
#      them. Otherwise skip. With --human or --app empty, nobody is that one.
#      Logins compare without case, as GitHub's do. A fork's PR is skipped
#      too: its code is anyone's, and the human's `/review` doesn't bring
#      it in.
#   2. A `/review` reviews only a head whose checks passed; otherwise
#      checks-not-passed, which the post job says in a failure comment.
#   3. A draft gets no review, unless `/review` forced it.
#   4. One report per commit: a head with a report is skipped, unless
#      `/review` forced it.
#   5. A diff over LIMIT changed lines gets the "too large" note, forced or
#      not.
#
# Prints, for $GITHUB_OUTPUT:
#   decision=review|skip|too-large|checks-not-passed
#   reason=<one line, for the run's log>
#   changed=<the diff's changed lines>
#   limit=<LIMIT, which the "too large" note states>

set -euo pipefail

# About 1,500 changed lines, the most one review covers well.
LIMIT=1500

die() { printf 'error: %s\n' "$1" >&2; exit 1; }

event="" actor="" rerun_by="" human="" app="" draft="" head="" checks="" fork="" reports="" diff=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --event) event="$2" ;;
    --actor) actor="$2" ;;
    --rerun-by) rerun_by="$2" ;;
    --human) human="$2" ;;
    --app) app="$2" ;;
    --draft) draft="$2" ;;
    --head) head="$2" ;;
    --checks) checks="$2" ;;
    --fork) fork="$2" ;;
    --reports) reports="$2" ;;
    --diff) diff="$2" ;;
    *) die "unknown argument: $1" ;;
  esac
  shift 2
done
[[ -n "$head" && -f "$reports" && -f "$diff" ]] || die "usage: see the comment at the top of $0"

# Lines added or removed inside hunks: a file's `---` and `+++` headers come
# before its first hunk, and a removed `-- x` line inside one still counts.
changed="$(awk '/^diff --git / { hunk = 0; next } /^@@ / { hunk = 1; next } hunk && /^[-+]/ { n++ } END { print n + 0 }' "$diff")"

decide() {
  echo "decision=$1"
  echo "reason=$2"
  echo "changed=$changed"
  echo "limit=$LIMIT"
  exit 0
}

# is LOGIN WHO: LOGIN is WHO's login, and WHO's login is set. Case is
# ignored: GitHub logins ignore it.
lower() { tr '[:upper:]' '[:lower:]' <<<"$1"; }
is() { [[ -n "$2" && "$(lower "$1")" == "$(lower "$2")" ]]; }

# The actor check. A `/review` comment counts only from the human; any other
# event from the human or the studio app. Whoever re-ran the run must pass
# the same check.
studio() { is "$1" "$human" || is "$1" "$app"; }
if [[ "$event" == issue_comment ]]; then
  if ! is "$actor" "$human" || ! is "$rerun_by" "$human"; then
    decide skip "/review counts only from the human, not from ${actor:-nobody} (run by ${rerun_by:-nobody})."
  fi
elif [[ "$event" == pull_request ]]; then
  if ! studio "$actor" || ! studio "$rerun_by"; then
    decide skip "${actor:-nobody} (run by ${rerun_by:-nobody}) is neither the human nor the studio app."
  fi
else
  die "unknown event: $event"
fi

[[ "$fork" == false ]] || decide skip "The PR's head is in another repo: a fork's code is never reviewed."

forced=false
[[ "$event" == issue_comment ]] && forced=true

if [[ "$forced" == true && "$checks" != success ]]; then
  decide checks-not-passed "The baseline checks on $head are ${checks:-unknown}, not passed: /review reviews only a commit whose checks passed."
fi

# A draft gets no review unless the human asks for one.
[[ "$forced" == true || "$draft" == false ]] || decide skip "The PR is a draft."

# One report per commit: a re-run, or a second event on the same head, exits.
if [[ "$forced" == false ]] && grep -qxF "$head" "$reports"; then
  decide skip "$head already has a review report; comment /review to force another."
fi

if ((changed > LIMIT)); then
  decide too-large "The diff changes $changed lines, over $LIMIT: too large to review well."
fi

decide review "Nothing stops a review."
