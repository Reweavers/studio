#!/usr/bin/env bash
#
# A PR's earlier review reports, from its reviews as the API lists them:
# which commits already have one, for scripts/review-gate.sh, and the last
# one that is a review, for the model to say which of its findings are fixed
# or still stand. Model-free.
#
# A review report is a review by the studio app (--app) whose body opens
# with `<!-- studio:review-report <SHA> -->`: anyone can type the marker, so
# only the app's reviews count, and with --app empty none does. A "too
# large" note is a report too, so its commit is reported, but it has no
# findings to follow up: its second line is `<!-- studio:too-large -->`,
# which review-report.sh writes and the model's text can't forge.
#
# Usage:
#   scripts/review-reports.sh --reviews FILE --app LOGIN --reported OUT --earlier OUT
#
# --reviews is a JSON array of the PR's reviews, oldest first. It writes to
# --reported the reported SHAs, one per line, and to --earlier the last
# report that is a review, without its marker, or a line saying there is
# none.

set -euo pipefail

die() { printf 'error: %s\n' "$1" >&2; exit 1; }

reviews="" app="" reported="" earlier="" app_set=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --reviews) reviews="$2" ;;
    --app) app="$2" app_set=true ;;
    --reported) reported="$2" ;;
    --earlier) earlier="$2" ;;
    *) die "unknown argument: $1" ;;
  esac
  shift 2
done
[[ -f "$reviews" && "$app_set" == true && -n "$reported" && -n "$earlier" ]] ||
  die "usage: $0 --reviews FILE --app LOGIN --reported OUT --earlier OUT"

MARKER='^<!-- studio:review-report [0-9a-f]{40} -->\n'
reports="$(jq -c --arg app "$app" --arg marker "$MARKER" '
  [.[] | select($app != "" and .user.login == $app and (.body | type) == "string")
       | select(.body | test($marker))]' "$reviews")"

jq -r '.[].body | capture("^<!-- studio:review-report (?<sha>[0-9a-f]{40}) -->").sha' <<<"$reports" >"$reported"

jq -r --arg marker "$MARKER" '
  [.[] | select(.body | test($marker + "<!-- studio:too-large -->") | not)]
  | if length == 0 then "No earlier review report: this is the first review of this PR."
    else "# The last review report, on commit \(.[-1].commit_id)\n\n" + (.[-1].body | sub($marker; ""))
    end' <<<"$reports" >"$earlier"
