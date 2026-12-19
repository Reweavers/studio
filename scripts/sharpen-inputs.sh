#!/usr/bin/env bash
#
# Sharpen's inputs: from what scripts/sharpen-gather.sh found on every
# project's PRs, the words the model reads, numbered I1, I2, … Model-free,
# and it reads and posts nothing.
#
# Only the human's and the studio app's words count, and only those after
# "covered until" (--since; empty for no sharpen PR yet) and up to --until,
# the time the run gathered at, which the sharpen PR records as its own
# "covered until":
#
# - finding: a finding marked "No standard yet." in a review report, a
#   review by the studio app opening with `<!-- studio:review-report SHA -->`.
#   Each review covers the whole PR, so a finding that stands recurs in
#   every report, its line moving as the PR does: one title counts once,
#   from the latest report, and not at all if a report up to --since
#   already had it, since that one was covered. Review raises a problem
#   that recurs as one finding, so one title is one problem. Only the
#   finding's basis, its last line, marks it.
# - reply: the human's comment on a PR's conversation after its first
#   review report, which may dispute a finding: the model judges whether it
#   does. Not a `/review` command.
# - review: the human's own PR review with words in its body, whatever it
#   concluded: requested changes, approved or commented.
# - review-comment: the human's comment on a line, in any review, saying
#   whether that review requested changes.
#
# Usage:
#   scripts/sharpen-inputs.sh --found FILE --human LOGIN --app LOGIN \
#     --since TIME|'' --until TIME --inputs OUT --text OUT
#
# The found file:
#
#   { "org": "…",
#     "projects": [ { "name": "…",
#       "prs": [ { "number", "url", "title", "author",
#         "reviews": [ { "id", "author", "state", "body", "submitted", "url" } ],
#         "comments": [ { "author", "body", "created", "url" } ],
#         "review_comments": [ { "author", "body", "created", "url",
#                                "path", "line", "review" } ] } ] } ] }
#
# Every time is ISO 8601 in UTC to the second, as GitHub gives it. It
# writes the inputs as a JSON list to --inputs, the text the model reads to
# --text, and prints, for $GITHUB_OUTPUT:
#   inputs=<how many>
# With none, the run ends before the model starts. A found file it can't
# read exits 1 with the reason, and writes nothing.

set -euo pipefail

die() { printf 'error: %s\n' "$1" >&2; exit 1; }

found="" human="" app="" since="" until="" inputs="" text="" since_set=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --found) found="$2" ;;
    --human) human="$2" ;;
    --app) app="$2" ;;
    --since) since="$2" since_set=true ;;
    --until) until="$2" ;;
    --inputs) inputs="$2" ;;
    --text) text="$2" ;;
    *) die "unknown argument: $1" ;;
  esac
  shift 2 || die "$1 needs a value"
done
time_re='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$'
[[ -f "$found" && "$since_set" == true && -n "$inputs" && -n "$text" ]] || die "usage: see the comment at the top of $0"
[[ -z "$since" || "$since" =~ $time_re ]] || die "--since must be YYYY-MM-DDTHH:MM:SSZ or empty, not '$since'"
[[ "$until" =~ $time_re ]] || die "--until must be YYYY-MM-DDTHH:MM:SSZ, not '$until'"
jq -e 'type == "object" and (.projects | type) == "array"' "$found" >/dev/null 2>&1 ||
  die "the found file isn't JSON with a projects list"

tmp="$(mktemp "${TMPDIR:-/tmp}/sharpen-inputs.XXXXXX")"
trap 'rm -f "$tmp"' EXIT

jq --arg human "$human" --arg app "$app" --arg since "$since" --arg until "$until" '
  # A login, as GraphQL gives an app (`slug`) or REST does (`slug[bot]`).
  def bare: (. // "") | ascii_downcase | sub("\\[bot\\]$"; "");
  def is($who): ($who | bare) as $w | $w != "" and bare == $w;
  def window: ($since == "" or . > $since) and . <= $until;
  def report_marker: "^<!-- studio:review-report [0-9a-f]{40} -->\n";

  # A report'"'"'s findings, as scripts/review-report.sh writes them: under
  # its severity'"'"'s heading, "1. **title** at where", the why indented by
  # three spaces, then the basis it stands on.
  def findings:
    reduce (split("\n")[]) as $line ({severity: null, items: []};
      if $line | test("^### ") then
        .severity = ({"### Blocking": "blocking", "### Suggestions": "suggestion", "### Lessons": "lesson"}[$line])
      elif .severity != null and ($line | test("^1\\. \\*\\*")) then
        .items += [{severity: .severity, head: $line, lines: []}]
      elif .severity != null and (.items | length) > 0 and ($line | test("^   |^$")) then
        .items[-1].lines += [$line]
      else . end)
    | .items[]
    | (.head | capture("^1\\. \\*\\*(?<title>.*?)\\*\\*(?: at (?<where>.*))?$")) as $h
    | {severity, title: $h.title, where: $h.where,
       text: (.lines | map(sub("^   "; "")) | join("\n") | sub("^\\s+"; "") | sub("\\s+$"; "")),
       unstandard: ([.lines[] | select(test("\\S"))] | last // "" | test("^   No standard yet\\."))};

  [.projects[] as $p | $p.prs[] as $pr
   | ([$pr.reviews[] | select((.author | is($app)) and ((.body // "") | test(report_marker)))]
      | sort_by(.submitted)) as $reports

   # Findings with no standard yet, once each, from the latest report.
   | ([$reports[] | select(.submitted | window) as $r | $r.body | findings | select(.unstandard)
       | . + {report: $r}]
      | group_by(.title) | map(last)
      | map(select(.title as $t | [$reports[] | select(.submitted | window | not) | select(.submitted <= $until)
          | .body | findings | select(.unstandard and .title == $t)] | length == 0))
      | .[]
      | {kind: "finding", project: $p.name, pr: $pr.number, pr_url: $pr.url, pr_title: $pr.title,
         url: .report.url, created: .report.submitted, by: "the studio app",
         severity, title, where, text}),

   # The human replies after a review report, which may dispute a
   # finding; not the `/review` command.
   ([$reports[].submitted] | min) as $first
   | ($pr.comments[] | select($first != null and (.author | is($human)) and .created > $first
        and (.created | window) and ((.body // "") | test("^\\s*/review\\s*$"; "i") | not))
      | {kind: "reply", project: $p.name, pr: $pr.number, pr_url: $pr.url, pr_title: $pr.title,
         url, created, by: "the human", text: ((.body // "") | sub("\\s+$"; ""))}),

   # The human PR reviews with words in them, and the comments on lines
   # in them; a pending review is not submitted.
   ($pr.reviews[] | select((.author | is($human)) and .state != "PENDING"
        and (.submitted | window) and ((.body // "") | test("\\S")))
      | {kind: "review", project: $p.name, pr: $pr.number, pr_url: $pr.url, pr_title: $pr.title,
         url, created: .submitted, by: "the human", state, text: (.body | sub("\\s+$"; ""))}),
   ([$pr.reviews[] | {key: "\(.id)", value: .state}] | from_entries) as $states
   | ($pr.review_comments[] | select((.author | is($human)) and (.created | window) and ((.body // "") | test("\\S")))
      | {kind: "review-comment", project: $p.name, pr: $pr.number, pr_url: $pr.url, pr_title: $pr.title,
         url, created, by: "the human", path, line, state: $states["\(.review)"],
         text: (.body | sub("\\s+$"; ""))})
  ]
  | sort_by(.created) | to_entries | map(.value + {id: "I\(.key + 1)"})
' "$found" >"$tmp" 2>&1 || die "the found file can't be read: $(sed 's/^jq: error ([^)]*): //' "$tmp")"

jq -r --arg since "$since" --arg until "$until" '
  "# Sharpen'"'"'s inputs",
  "",
  "\(length) input\(if length == 1 then "" else "s" end) from the projects'"'"' PRs, after \(if $since == "" then "the start" else $since end) and up to \($until).",
  (.[] |
    "",
    "## \(.id): \({finding: "a finding marked \"no standard yet\"", reply: "a reply by the human after a review report",
      review: "the human'"'"'s review\(.state | if . == "CHANGES_REQUESTED" then ", requesting changes" elif . == "APPROVED" then ", approving" else "" end)",
      "review-comment": "the human'"'"'s comment on \(.path)\(if .line then ":\(.line)" else "" end)\(if .state == "CHANGES_REQUESTED" then ", in a review requesting changes" else "" end)"}[.kind])",
    "",
    "\(.project) PR #\(.pr), \"\(.pr_title)\" (\(.pr_url)), by \(.by) at \(.created): \(.url)",
    "",
    (if .kind == "finding" then
       "**\(.title)**\(if .where then " at \(.where)" else "" end), \(.severity)", "", .text
     else .text end))
' "$tmp" >"$text"
jq . "$tmp" >"$inputs"
echo "inputs=$(jq length "$tmp")"
