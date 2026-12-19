#!/usr/bin/env bash
#
# Sharpen's reads: every project's PRs touched since "covered until", with
# their reviews, conversation comments and comments on lines, printed as the
# found file scripts/sharpen-inputs.sh reads. Model-free, and it judges
# nothing: whose words count and which fall in the window is the inputs
# step's. Its header gives the shape.
#
# A PR counts when it was updated after --since, which any new review or
# comment does; with --since empty, every PR. Each PR's reviews are read
# whole, so the inputs step can tell a finding that stands from one already
# covered; its comments only from --since on.
#
# Usage: scripts/sharpen-gather.sh --org ORG --since TIME|'' PROJECT...
#
# Needs gh with a token that reads Pull requests and Issues on every
# project: the studio app's, narrowed to those. List the projects with
# scripts/list-projects.sh, which needs Contents read.

set -euo pipefail

die() { printf 'error: %s\n' "$1" >&2; exit 1; }

org="" since="" since_set=false
while [[ $# -gt 0 && "$1" == --* ]]; do
  case "$1" in
    --org) org="$2" ;;
    --since) since="$2" since_set=true ;;
    *) die "unknown argument: $1" ;;
  esac
  shift 2 || die "$1 needs a value"
done
[[ -n "$org" && "$since_set" == true ]] || die "usage: sharpen-gather.sh --org ORG --since TIME|'' PROJECT..."

# project NAME: one project's entry.
project() {
  local name="$1" prs number entries=()
  prs="$(gh api --paginate "repos/$org/$name/pulls?state=all&sort=updated&direction=desc&per_page=100" \
    --jq '.[] | {number, url: .html_url, title, author: (.user.login // ""), updated: .updated_at}' |
    jq -sc --arg since "$since" 'map(select($since == "" or .updated > $since))')"
  for number in $(jq -r '.[].number' <<<"$prs"); do
    local reviews comments review_comments
    reviews="$(gh api --paginate "repos/$org/$name/pulls/$number/reviews?per_page=100" \
      --jq '.[] | {id, author: (.user.login // ""), state, body: (.body // ""), submitted: .submitted_at, url: .html_url}' | jq -sc .)"
    comments="$(gh api --paginate "repos/$org/$name/issues/$number/comments?per_page=100${since:+&since=$since}" \
      --jq '.[] | {author: (.user.login // ""), body: (.body // ""), created: .created_at, url: .html_url}' | jq -sc .)"
    review_comments="$(gh api --paginate "repos/$org/$name/pulls/$number/comments?per_page=100${since:+&since=$since}" \
      --jq '.[] | {author: (.user.login // ""), body: (.body // ""), created: .created_at, url: .html_url,
                   path, line, review: .pull_request_review_id}' | jq -sc .)"
    entries+=("$(jq -cn --argjson pr "$(jq -c --argjson n "$number" '.[] | select(.number == $n) | del(.updated)' <<<"$prs")" \
      --argjson reviews "$reviews" --argjson comments "$comments" --argjson review_comments "$review_comments" \
      '$pr + {reviews: $reviews, comments: $comments, review_comments: $review_comments}')")
  done
  printf '%s\n' ${entries[@]+"${entries[@]}"} | jq -sc --arg name "$name" '{name: $name, prs: map(select(. != null))}'
}

{
  for name in "$@"; do
    project "$name"
  done
} | jq -s --arg org "$org" '{org: $org, projects: .}'
