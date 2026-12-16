#!/usr/bin/env bash
#
# Which user report explore takes next: the decision its pick job makes,
# model-free, before it claims anything or any model starts.
#
# Usage:
#   scripts/explore-pick.sh --event issues|workflow_dispatch --label NAME \
#     --actor LOGIN --rerun-by LOGIN --human LOGIN --app LOGIN \
#     --paused VALUE --issues FILE
#
# --event is the run's event: issues for `needs-triage` applied, as --label
# names, workflow_dispatch for a run by hand. --actor is the event's actor,
# --rerun-by whoever started this attempt. --paused is the organisation
# variable STUDIO_PAUSED, empty when unset.
#
# --issues is a JSON list of the project's open issues labelled
# `needs-triage`, as GraphQL gives them:
#   {number, title, created, author, edited, editor,
#    comments: [{author, created, edited, editor, body}]}
# edited and editor are null when nobody edited the body or comment since
# it was posted. A login is as REST gives an app (`slug[bot]`) or GraphQL
# does (`slug`). Times are ISO 8601 in UTC, as GitHub gives them.
#
# Rules, in order:
#   1. The actor check. `needs-triage` counts from the human, who applies it
#      or files the issue through the "User report" form that applies it, or
#      from the studio app: a finished run applies it again to the oldest
#      labelled issue to start the next run, because explore's token has
#      neither the Contents write a repository dispatch needs nor the
#      Actions write a workflow dispatch does. Any other label: skip. A run
#      by hand counts from either, and a re-run only by them. Otherwise
#      skip. With --human or --app empty, nobody is that one. Logins compare
#      without case, as GitHub's do.
#   2. STUDIO_PAUSED set: skip.
#   3. The oldest labelled issue, by when it was opened, that the human
#      filed (a user report is the human's: an issue anyone else filed
#      never reaches the model, whoever labelled it), and whose latest
#      explore report (a studio app comment starting with the hidden
#      `<!-- studio:explore -->` marker) is not newer than the human's last
#      word on it: filing it, editing its body, or posting or editing a
#      comment. Anyone else's comments and edits are no news. GitHub keeps
#      only the latest editor of a body, so an edit by anyone else after
#      the human's hides the human's; under "Collaborators only" nobody
#      else edits. None left:
#      skip, and the passed-over issues keep their label.
#
# Prints, for $GITHUB_OUTPUT:
#   decision=take|skip
#   reason=<one line, for the run's log>
# and on take:
#   issue=<number>

set -euo pipefail

die() { printf 'error: %s\n' "$1" >&2; exit 1; }

event="" label="" actor="" rerun_by="" human="" app="" paused="" issues=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --event) event="$2" ;;
    --label) label="$2" ;;
    --actor) actor="$2" ;;
    --rerun-by) rerun_by="$2" ;;
    --human) human="$2" ;;
    --app) app="$2" ;;
    --paused) paused="$2" ;;
    --issues) issues="$2" ;;
    *) die "unknown argument: $1" ;;
  esac
  shift 2 || die "$1 needs a value"
done
[[ -f "$issues" ]] || die "usage: see the comment at the top of $0"
jq -e 'type == "array"' "$issues" >/dev/null 2>&1 || die "--issues isn't a JSON list"

skip() {
  echo "decision=skip"
  echo "reason=$1"
  exit 0
}

# shellcheck source=lib/logins.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/logins.sh"
studio() { is "$1" "$human" || is "$1" "$app"; }

# The actor check.
case "$event" in
  issues) [[ "$label" == needs-triage ]] || skip "Explore starts on needs-triage, not on ${label:-no label}." ;;
  workflow_dispatch) ;;
  *) skip "Explore doesn't start on a ${event:-missing} event." ;;
esac
if ! studio "$actor" || ! studio "$rerun_by"; then
  skip "${actor:-nobody} (run by ${rerun_by:-nobody}) is neither the human nor the studio app."
fi

[[ -z "$paused" ]] || skip "STUDIO_PAUSED is set: the human has taken the subscription's limits back."

[[ "$(jq length "$issues")" -gt 0 ]] || skip "No issue labelled needs-triage is left."

result="$(jq -c --arg human "$(bare "$human")" --arg app "$(bare "$app")" '
  def bare: (. // "") | ascii_downcase | sub("\\[bot\\]$"; "");
  def by($who): $who != "" and bare == $who;
  map(. as $i
    | ([(if (.author | by($human)) then .created else empty end),
        (if (.editor | by($human)) then .edited else empty end),
        (.comments[] | select(.author | by($human)) | .created),
        (.comments[] | select(.editor | by($human)) | .edited)] | max) as $word
    | ([.comments[] | select((.author | by($app)) and ((.body // "") | startswith("<!-- studio:explore -->")))
        | .created] | max) as $report
    | {number, created, theirs: (.author | by($human) | not),
       fresh: ($report != null and ($word == null or $report > $word))})
  | {take: (map(select((.fresh or .theirs) | not)) | sort_by(.created, .number) | first | .number // null),
     passed: [.[] | select(.fresh) | .number] | sort,
     theirs: [.[] | select(.theirs) | .number] | sort}' "$issues")"

number="$(jq -r '.take // empty' <<<"$result")"
if [[ -z "$number" ]]; then
  skip "No issue labelled needs-triage has something new to explore. $(jq -r '
    (if (.passed | length) > 0 then "An explore report is newer than the human'"'"'s last word on \(.passed | map("#\(.)") | join(", ")). " else "" end)
    + (if (.theirs | length) > 0 then "The human didn'"'"'t file \(.theirs | map("#\(.)") | join(", "))." else "" end)' <<<"$result")"
fi

echo "decision=take"
echo "reason=Takes #$number, the oldest issue labelled needs-triage with something new to explore."
echo "issue=$number"
