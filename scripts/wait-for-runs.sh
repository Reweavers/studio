#!/usr/bin/env bash
#
# Waits until every workflow run for a commit has completed, then prints each
# run's conclusion and exits 0 if all succeeded (or were skipped), 1 if any
# didn't, 2 on timeout. Under a failed run it prints its failed jobs' error
# annotations: the ##[error] lines, so the cause shows without the log.
# Then it prints every job's notices, such as the decision each studio gate
# writes, under the job's name.
#
# It reads workflow runs, not their jobs' check runs: GitHub can leave a
# finished job's check run "in progress" for good, which hangs
# `gh pr checks --watch`, while the run around it reports completed.
#
# It leaves out a comment's runs, which GitHub files under the default
# branch's latest commit whatever PR they work on.
#
# It also waits for, prints and counts the commit's check runs that no
# Actions job owns, such as `automated review`, which the review's post job
# creates with the API, already completed. No workflow run reports those.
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
poll="${WAIT_FOR_RUNS_POLL:-15}"

# One line per workflow run: id, status, conclusion, name, event, url. A
# comment's run is left out: GitHub files it under the default branch's
# latest commit, but a `/review` checks and reviews a PR, not this commit.
runs() {
  gh run list -R "$repo" --commit "$sha" -L 100 \
    --json databaseId,workflowName,event,status,conclusion,url \
    -q 'map(select(.event != "issue_comment")) | sort_by(.databaseId)[] | [.databaseId, .status, .conclusion, .workflowName, .event, .url] | @tsv'
}

# The same, for check runs no Actions job owns; the API's default filter
# keeps only the latest of each name. Their event is the app that made them.
other_checks() {
  gh api "repos/$repo/commits/$sha/check-runs?per_page=100" \
    -q '.check_runs | map(select(.app.slug != "github-actions")) | sort_by(.id)[]
      | [.id, .status, (.conclusion // ""), .name, .app.slug, .html_url] | @tsv'
}

# A failed run's failed jobs and their failure annotations, indented. The
# runner's "Process completed with exit code N." shows only when it is all
# a job has.
failed_jobs() {
  local job name
  gh run view "$1" -R "$repo" --json jobs \
    -q '.jobs[] | select(.conclusion == "failure") | [.databaseId, .name] | @tsv' |
    while IFS=$'\t' read -r job name; do
      echo "    $name:"
      gh api "repos/$repo/check-runs/$job/annotations" \
        -q '[.[] | select(.annotation_level == "failure") | .message] | unique
          | (map(select(test("^Process completed with exit code") | not)) | if length > 0 then . else null end) as $real
          | ($real // .)[] | "      " + (split("\n")[0])'
    done
}

# Each notice of the commit's Actions jobs, as `notice  JOB  TITLE: MESSAGE`,
# for the jobs of the runs kept above: a comment's run is left out here too.
# Only jobs with annotations are asked for theirs. The API keeps the latest
# check run of each name, so a re-run's notices replace the first attempt's.
# A job's name stays out of the jq filter, and is joined with tabs, not
# @tsv, which would escape its backslashes: names can hold both. Any read
# that fails fails the whole, so no notice goes missing without a word.
notices() {
  local kept list job name url run lines line status=0
  kept=" $(awk -F'\t' '$6 ~ /\/actions\/runs\// { printf "%s ", $1 }' <<<"$current")"
  list="$(gh api "repos/$repo/commits/$sha/check-runs?per_page=100" \
    -q '.check_runs | map(select(.app.slug == "github-actions" and (.output.annotations_count // 0) > 0))
      | sort_by(.id)[] | [.id, .name, .html_url] | map(tostring) | join("\t")')" || return 1
  while IFS=$'\t' read -r job name url; do
    [[ -n "$job" ]] || continue
    run="$(sed -n 's#.*/actions/runs/\([0-9]*\)/job/.*#\1#p' <<<"$url")"
    [[ -n "$run" && "$kept" == *" $run "* ]] || continue
    lines="$(gh api "repos/$repo/check-runs/$job/annotations" \
      -q '.[] | select(.annotation_level == "notice")
        | (if (.title // "") != "" then .title + ": " else "" end) + (.message | split("\n")[0])')" || {
      status=1
      continue
    }
    while IFS= read -r line; do
      [[ -z "$line" ]] || printf 'notice     %s  %s\n' "$name" "$line"
    done <<<"$lines"
  done <<<"$list"
  return $status
}

started=$SECONDS
previous=""
while true; do
  current="$(runs || true)"
  if [[ -n "$current" ]]; then
    checks="$(other_checks || true)"
    [[ -z "$checks" ]] || current+=$'\n'"$checks"
  fi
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
while IFS=$'\t' read -r id _ conclusion name event url; do
  printf '%-10s %s (%s)  %s\n' "$conclusion" "$name" "$event" "$url"
  case "$conclusion" in
    success | skipped | neutral) ;;
    *)
      failed=1
      # Only workflow runs have jobs; a check run's own failure is its title.
      if [[ "$url" == */actions/runs/* ]]; then
        failed_jobs "$id" || echo "    (could not read its jobs)"
      else
        gh api "repos/$repo/check-runs/$id" -q '.output.title // empty' | sed 's/^/    /' || true
      fi
      ;;
  esac
done <<<"$current"
notices || echo "(could not read the jobs' notices)"
exit $failed
