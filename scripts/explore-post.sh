#!/usr/bin/env bash
#
# Explore's posting step, the text half: from the harness step's findings
# file, the explore report and the label swap. Model-free, and it posts
# nothing: the workflow does that.
#
# Usage:
#   scripts/explore-post.sh --findings FILE --issue N --run-url URL --text OUT
#
# The findings file is the harness step's structured output
# (tasks/explore/findings.schema.json):
#   { "category": "easy-call" | "needs-human" | "needs-info" | "not-a-bug"
#                 | "likely-duplicate",
#     "found": "…", "reproduction": "…", "cause": "…",
#     "questions": ["…"], "duplicates": [N, …],
#     "ticket": { "title": "…", "body": "…" } }
# needs-info must ask the user at least one question, likely-duplicate must
# name at least one other issue, and easy-call must propose a ticket with a
# title and a body. Questions, duplicates and a ticket are shown only in
# their own category.
#
# OUT is the explore report: the hidden `<!-- studio:explore -->` marker that
# explore-pick.sh finds, the category, what was found, how it was
# reproduced, where the cause likely lies, and the category's extra. The
# model wrote the text: it can't mention anyone, carry HTML (so no forged
# marker), or link an issue. Only the duplicates, which are numbers, link.
#
# Prints, for $GITHUB_OUTPUT:
#   category=<the category>
#   add=needs-info|ready-for-human
#   remove=<comma-separated labels to take off: agent-working and the other>
# It never adds `ready-for-agent`: who may apply it is a dial, starting at
# the human only. A findings file it won't post from exits 1 with the
# reason, and writes nothing.

set -euo pipefail

die() { printf 'error: %s\n' "$1" >&2; exit 1; }

findings="" issue="" run_url="" text=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --findings) findings="$2" ;;
    --issue) issue="$2" ;;
    --run-url) run_url="$2" ;;
    --text) text="$2" ;;
    *) die "unknown argument: $1" ;;
  esac
  shift 2 || die "$1 needs a value"
done
[[ -f "$findings" && "$issue" =~ ^[0-9]+$ && -n "$text" ]] || die "usage: see the comment at the top of $0"

jq -e --argjson issue "$issue" '
  def text: type == "string" and test("\\S");
  type == "object"
  and (.category | IN("easy-call", "needs-human", "needs-info", "not-a-bug", "likely-duplicate"))
  and (.found | text) and (.reproduction | text) and (.cause | type == "string")
  and (.questions | type == "array" and all(text))
  and (.duplicates | type == "array" and all(type == "number" and . > 0 and floor == . and . != $issue))
  and (.ticket | type == "object" and (.title | type == "string") and (.body | type == "string"))
  and (.category != "needs-info" or (.questions | length > 0))
  and (.category != "likely-duplicate" or (.duplicates | length > 0))
  and (.category != "easy-call" or ((.ticket.title | text) and (.ticket.body | text)))
' "$findings" >/dev/null 2>&1 ||
  die "the findings file isn't findings: a known category, what was found and how it was reproduced as text, the cause as text, questions as a list of text (one at least for needs-info), duplicates as a list of other issues' numbers (one at least for likely-duplicate), and a ticket with a title and body (both filled for easy-call)"

category="$(jq -r .category "$findings")"

jq -r --arg run "$run_url" '
  # The model wrote this text: no HTML, so no forged marker; no @mentions;
  # no issue reference, as #n, GH-n or an issue or PR URL, so it links none.
  def safe: gsub("\r"; "") | gsub("<"; "&lt;") | gsub("@(?<w>[A-Za-z0-9])"; "@​\(.w)")
    | gsub("(?<r>#|\\b[Gg][Hh]-|/issues/|/pull/)(?<d>[0-9])"; "\(.r)​\(.d)");
  def oneline: safe | gsub("\\s+"; " ") | sub("^ "; "") | sub(" $"; "");
  def quoted: safe | sub("\\s+$"; "") | split("\n") | map(if test("\\S") then "> " + . else ">" end) | join("\n");
  {"easy-call": "easy call", "needs-human": "needs a human", "needs-info": "needs info from the user",
   "not-a-bug": "not a bug", "likely-duplicate": "likely duplicate"} as $names
  | "<!-- studio:explore -->",
    "**Explore report: \($names[.category])**",
    "",
    "**What it found:** \(.found | safe)",
    "",
    "**Reproduction:** \(.reproduction | safe)",
    "",
    "**Where the cause likely lies:** \(if (.cause | test("\\S")) then .cause | safe else "not found" end)",
    "",
    (if .category == "easy-call" then
      "**Proposed ticket:** \(.ticket.title | oneline)", "", (.ticket.body | quoted), "",
      "If it is right, label this issue `ready-for-agent` or file the ticket; otherwise close the issue or take it on."
    elif .category == "needs-info" then
      "**Questions for the user:**", "",
      (.questions | to_entries[] | "\(.key + 1). \(.value | oneline)"), "",
      "Relay these to the user, add their answers here, then apply `needs-triage` again."
    elif .category == "likely-duplicate" then
      "**Likely a duplicate of** \(.duplicates | unique | map("#\(.)") | join(", ")).", "",
      "If so, close this issue; otherwise say why here and apply `needs-triage` again, or take it on."
    elif .category == "not-a-bug" then
      "If you agree, tell the user and close this issue; otherwise say why here and apply `needs-triage` again, or take it on."
    else
      "This needs your decision: label it `ready-for-agent` once it is a ticket the implementer can build, close it, or take it on."
    end),
    "",
    "Posted by [explore](\($run)). The model wrote the report above; a model-free step posted it."
' "$findings" >"$text"

if [[ "$category" == needs-info ]]; then
  add=needs-info remove=agent-working,ready-for-human
else
  add=ready-for-human remove=agent-working,needs-info
fi
echo "category=$category"
echo "add=$add"
echo "remove=$remove"
