#!/usr/bin/env bash
#
# Every project in an organisation, one name per line: the repos, not
# archived, whose default branch holds the stamp file. The setup script and
# the upgrade workflow both find projects this way.
#
# Usage: list-projects.sh ORG
#
# Needs gh logged in, or GH_TOKEN set, with read access to the repos. Projects
# are public, so any token sees them.

set -euo pipefail

org="${1:?usage: list-projects.sh ORG}"
# Listed first, so a failed listing fails this script instead of listing none.
names="$(gh repo list "$org" --limit 500 --no-archived --json name --jq '.[].name')"
for name in $names; do
  gh api "repos/$org/$name/contents/.github/studio-stamp.json" >/dev/null 2>&1 && echo "$name"
done
exit 0
