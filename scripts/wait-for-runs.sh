#!/usr/bin/env bash
#
# Waits until every workflow run for a commit has completed, then prints each
# run's conclusion and exits 0 if all succeeded (or were skipped), 1 if any
# didn't, 2 on timeout.
#
# It reads workflow runs, not check runs: GitHub can leave a finished job's
# check run "in progress" for good, which hangs `gh pr checks --watch`, while
# the run around it reports completed.
#
# A commit's runs start a few seconds apart, so it waits until it has seen the
# same completed runs on two polls in a row. With no run after 2 minutes, it
# times out: nothing ran on that commit.
#
# Usage: scripts/wait-for-runs.sh OWNER/REPO COMMIT [TIMEOUT_MINUTES]   (default 30)

set -euo pipefail

if [[ $# -lt 2 ]]; then
  sed -n 's/^# Usage: //p' "$0" >&2
  exit 2
fi
repo="$1" timeout_minutes="${3:-30}"
# The runs filter takes only a full SHA.
sha="$(gh api "repos/$repo/commits/$2" -q .sha)"
poll=15

runs() {
  gh run list -R "$repo" --commit "$sha" -L 100 \
    --json databaseId,workflowName,event,status,conclusion,url \
    -q 'sort_by(.databaseId)[] | [.databaseId, .status, .conclusion, .workflowName, .event, .url] | @tsv'
}

started=$SECONDS
previous=""
while true; do
  current="$(runs || true)"
  if [[ -n "$current" ]] && ! cut -f2 <<<"$current" | grep -qv '^completed$' &&
    [[ "$current" == "$previous" ]]; then
    break
  fi
  previous="$current"
  waited=$((SECONDS - started))
  if [[ -z "$current" ]] && ((waited >= 120)); then
    echo "No workflow run for $sha on $repo after 2 minutes." >&2
    exit 2
  fi
  if ((waited >= timeout_minutes * 60)); then
    echo "Timed out after $timeout_minutes minutes; still running:" >&2
    awk -F'\t' '$2 != "completed" { print "  " $4 " (" $5 "): " $2 "  " $6 }' <<<"$current" >&2
    exit 2
  fi
  sleep "$poll"
done

failed=0
while IFS=$'\t' read -r _ _ conclusion workflow event url; do
  printf '%-10s %s (%s)  %s\n' "$conclusion" "$workflow" "$event" "$url"
  case "$conclusion" in
    success | skipped | neutral) ;;
    *) failed=1 ;;
  esac
done <<<"$current"
exit $failed
