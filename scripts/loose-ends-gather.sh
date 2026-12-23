#!/usr/bin/env bash
#
# The loose-ends task's reads: what the studio repo and every project hold
# that the tally (scripts/loose-ends-tally.sh) counts, printed as the found
# file it reads. Model-free, and it counts nothing: each list is GitHub's,
# trimmed to the fields the tally reads. Its header gives the shape.
#
# Per repo, the studio repo first:
#
# - open: its open issues and PRs, with labels, author, a PR's branch and
#   latest comment, at most 100 of each;
# - workflows: every workflow and its state, which shows one GitHub
#   disabled for inactivity;
# - scheduled_failures: scheduled runs that failed since 8 days ago, the
#   tally keeping the last 7;
# - alerts: open Dependabot alerts;
# - projects only, issue_runs: its issues.yml runs queued, waiting or in
#   progress,
#   the implementer's and explore's; and behind: null when no studio commit
#   since its stamp's changed the template's callers, check configs or
#   pinned set, or else the oldest such commit's time, or {since: null} for
#   a stamp naming no commit on the studio's main. Measured from the stamp:
#   until the upgrade's project leg carries the pinned set (#15), a project
#   it has followed counts as caught up on that too.
#
# Usage: scripts/loose-ends-gather.sh --org ORG --studio REPO --studio-dir DIR
#
# DIR is a checkout of the studio's main with its history. Needs gh with a
# token that reads Issues, Pull requests, Actions, Contents and Dependabot
# alerts on every repo: the studio app's, narrowed to those.

set -euo pipefail

die() { printf 'error: %s\n' "$1" >&2; exit 1; }

org="" studio="" studio_dir=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --org) org="$2" ;;
    --studio) studio="$2" ;;
    --studio-dir) studio_dir="$2" ;;
    *) die "unknown argument: $1" ;;
  esac
  shift 2 || die "$1 needs a value"
done
[[ -n "$org" && -n "$studio" && -d "$studio_dir/.git" ]] ||
  die "usage: loose-ends-gather.sh --org ORG --studio REPO --studio-dir DIR"

here="$(cd "$(dirname "$0")" && pwd)"
eight_days_ago="$(jq -rn 'now - 8 * 86400 | todate[0:10]')"

# What a project follows, as template/ paths: the studio-owned files and the
# pinned set.
owned=(template/package.json template/pnpm-lock.yaml template/pnpm-workspace.yaml template/.node-version)
while IFS= read -r path; do
  [[ -z "$path" || "$path" == '#'* ]] || owned+=("template/$path")
done <"$here/studio-owned.txt"

# shellcheck disable=SC2016 # GraphQL variables, not the shell's
query='query($owner: String!, $name: String!) {
  repository(owner: $owner, name: $name) {
    issues(states: OPEN, first: 100) {
      pageInfo { hasNextPage }
      nodes { url title createdAt author { login } labels(first: 50) { nodes { name } }
              comments(last: 1) { nodes { author { login } body } } }
    }
    pullRequests(states: OPEN, first: 100) {
      pageInfo { hasNextPage }
      nodes { url title createdAt isDraft headRefName author { login } labels(first: 50) { nodes { name } }
              comments(last: 1) { nodes { author { login } body } } }
    }
  }
}'

# repo NAME PROJECT: one repo's entry.
repo() {
  local name="$1" project="$2" open workflows failures alerts runs=0 behind=null stamp since
  open="$(gh api graphql -f query="$query" -f owner="$org" -f name="$name")"
  if jq -e '.data.repository | .issues.pageInfo.hasNextPage or .pullRequests.pageInfo.hasNextPage' >/dev/null <<<"$open"; then
    echo "::warning::$org/$name has over 100 open issues or PRs: only the first 100 of each are counted." >&2
  fi
  open="$(jq -c '.data.repository
    | [(.issues.nodes[] | . + {type: "issue", isDraft: false}), (.pullRequests.nodes[] | . + {type: "pr"})]
    | map({type, url, title, created: .createdAt, draft: .isDraft, author: (.author.login // ""),
           head: .headRefName,
           labels: [.labels.nodes[].name],
           last_comment: (.comments.nodes[0] | if . == null then null else {author: (.author.login // ""), body} end)})' <<<"$open")"
  workflows="$(gh api --paginate "repos/$org/$name/actions/workflows?per_page=100" \
    --jq '.workflows[] | {name, url: .html_url, state, path}' | jq -s .)"
  failures="$(gh api -X GET "repos/$org/$name/actions/runs" -f event=schedule -f status=failure \
    -f created=">=$eight_days_ago" -f per_page=100 \
    --jq '[.workflow_runs[] | {url: .html_url, title: "\(.name) #\(.run_number)", created: .created_at}]')"
  alerts="$(gh api --paginate "repos/$org/$name/dependabot/alerts?state=open&per_page=100" \
    --jq '.[] | {url: .html_url, title: "\(.dependency.package.name): \(.security_advisory.summary)", created: .created_at}' | jq -s .)"

  if [[ "$project" == true ]]; then
    if jq -e 'any(.path == ".github/workflows/issues.yml")' >/dev/null <<<"$workflows"; then
      for status in queued in_progress waiting; do
        runs=$((runs + $(gh api "repos/$org/$name/actions/workflows/issues.yml/runs?status=$status&per_page=1" --jq .total_count)))
      done
    fi
    # A stamp gone since the project was listed reads as naming no commit.
    stamp="$( (gh api "repos/$org/$name/contents/.github/studio-stamp.json" -H 'Accept: application/vnd.github.raw+json' || echo '{}') |
      jq -r '.commit // empty')"
    if [[ -n "$stamp" ]] && git -C "$studio_dir" merge-base --is-ancestor "$stamp" HEAD 2>/dev/null; then
      # The last line, the oldest: tail reads it all, so git never meets a closed pipe.
      since="$(TZ=UTC git -C "$studio_dir" log --date=format-local:%Y-%m-%dT%H:%M:%SZ --format=%cd \
        "$stamp..HEAD" -- "${owned[@]}" | tail -n 1)"
      [[ -z "$since" ]] || behind="$(jq -cn --arg since "$since" '{since: $since}')"
    else
      behind='{"since": null}'
    fi
  fi

  jq -n --arg name "$name" --argjson project "$project" --argjson open "$open" \
    --argjson workflows "$workflows" --argjson failures "$failures" --argjson alerts "$alerts" \
    --argjson runs "$runs" --argjson behind "$behind" '
    {name: $name, project: $project, open: $open, workflows: [$workflows[] | del(.path)],
     scheduled_failures: $failures, alerts: $alerts}
    + if $project then {issue_runs: $runs, behind: $behind} else {} end'
}

# Listed first, so a failed listing fails the run instead of counting none.
projects="$("$here/list-projects.sh" "$org")"
{
  repo "$studio" false
  for name in $projects; do
    repo "$name" true
  done
} | jq -s --arg org "$org" --arg studio "$studio" '{org: $org, studio: $studio, repos: .}'
