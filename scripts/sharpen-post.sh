#!/usr/bin/env bash
#
# Sharpen's posting step, the text half: from the harness step's outcome
# file and the inputs it read, the sharpen PR's body and its commits'
# messages. Model-free, and it posts nothing: the workflow does that.
#
# Usage:
#   scripts/sharpen-post.sh --outcome FILE --inputs FILE --projects "NAME ..." \
#     --since TIME|'' --until TIME --commits N --run-url URL \
#     --body OUT --messages OUT
#
# The outcome file is the harness step's structured output
# (tasks/sharpen/outcome.schema.json):
#   { "summary": "…",
#     "proposals": [ { "kind": "new-standard" | "standard-change" | "standard-retirement"
#                              | "review-task" | "baseline-check",
#                      "title": "…", "why": "…", "inputs": ["I1"],
#                      "dry_runs": [ { "project": "…", "result": "…" } ] } ],
#     "declined": [ { "inputs": ["I2"], "why": "…" } ] }
# --inputs is the list scripts/sharpen-inputs.sh wrote, --projects every
# project, and --commits how many commits the model made, one per proposal
# in the same order.
#
# The body's first line records "covered until", --until, as
# `<!-- studio:sharpen-covered-until <time> -->`, which the next run's gate
# reads. Then the model's summary, each proposal with the inputs it comes
# from, linked, and for a new baseline check its adoption dry run in every
# project, then each declined input and why. --messages gets one commit
# message per line, in the commits' order. The model wrote the text: it
# can't mention anyone, carry HTML (so no forged marker), or link an issue.
#
# Prints, for $GITHUB_OUTPUT:
#   proposals=<how many>
# With none, every input was declined: there is no commit, so no PR opens
# and "covered until" stays where it was. An outcome it won't post from
# exits 1 with the reasons, and writes nothing.

set -euo pipefail

die() { printf 'error: %s\n' "$1" >&2; exit 1; }

outcome="" inputs="" projects="" since="" until="" commits="" run_url="" body="" messages=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --outcome) outcome="$2" ;;
    --inputs) inputs="$2" ;;
    --projects) projects="$2" ;;
    --since) since="$2" ;;
    --until) until="$2" ;;
    --commits) commits="$2" ;;
    --run-url) run_url="$2" ;;
    --body) body="$2" ;;
    --messages) messages="$2" ;;
    *) die "unknown argument: $1" ;;
  esac
  shift 2 || die "$1 needs a value"
done
time_re='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$'
[[ -f "$outcome" && -f "$inputs" && -n "$body" && -n "$messages" ]] || die "usage: see the comment at the top of $0"
[[ -z "$since" || "$since" =~ $time_re ]] || die "--since must be YYYY-MM-DDTHH:MM:SSZ or empty, not '$since'"
[[ "$until" =~ $time_re ]] || die "--until must be YYYY-MM-DDTHH:MM:SSZ, not '$until'"
[[ "$commits" =~ ^[0-9]+$ ]] || die "--commits must be a count, not '$commits'"
jq -e 'type == "array"' "$inputs" >/dev/null 2>&1 || die "--inputs isn't a JSON list"
projects_json="$(jq -cn --arg p "$projects" '$p | split(" ") | map(select(. != ""))')"

# Shared by the body and the commit messages.
defs='
  # The model wrote this text: no HTML, so no forged marker; no @mentions;
  # no issue reference, as #n, GH-n or an issue or PR URL, so it links none.
  def safe: gsub("\r"; "") | gsub("<"; "&lt;") | gsub("@(?<w>[A-Za-z0-9])"; "@​\(.w)")
    | gsub("(?<r>#|\\b[Gg][Hh]-|/issues/|/pull/)(?<d>[0-9])"; "\(.r)​\(.d)");
  def oneline: safe | gsub("\\s+"; " ") | sub("^ "; "") | sub(" $"; "");
  def labels: {"new-standard": "New standard", "standard-change": "Standard changed",
    "standard-retirement": "Standard retired", "review-task": "Review task",
    "baseline-check": "New baseline check"};
  def kind: labels[.];
  # The workflow names the kind, so a title that begins by naming it, as
  # "Standard:" or its own label, loses that; the label of another kind stays, to
  # show a proposal that may have the wrong kind; a title of nothing else stays.
  def title($label): oneline as $t
    | ($t | sub("^(standards?|\($label))\\s*:\\s*"; ""; "i")) as $rest
    | if $rest == "" then $t else $rest end;
  def heading: (.kind | kind) as $label | "\($label): \(.title | title($label))";
'

problems="$(jq -r --slurpfile inputs "$inputs" --argjson projects "$projects_json" --argjson commits "$commits" "$defs"'
  def text: type == "string" and test("\\S");
  def kinds: labels | keys_unsorted;
  ([$inputs[0][].id]) as $ids
  | if type != "object" then "the outcome is not a JSON object"
    elif (.summary | text | not) then "summary must be text"
    elif (.proposals | type) != "array" or (.declined | type) != "array" then "proposals and declined must be lists"
    else
      (.proposals | to_entries[] | (.key + 1) as $n | .value |
        if type != "object" then "proposal \($n): not an object"
        else
          (if (.kind | IN(kinds[]) | not) then "proposal \($n): kind must be one of \(kinds | join(", "))" else empty end),
          (if (.title | text | not) or (.why | text | not) then "proposal \($n): title and why must be text" else empty end),
          (if (.inputs | type) != "array" or (.inputs | length) == 0 then "proposal \($n): it must come from an input"
           else empty end),
          (if (.dry_runs | type) != "array" or any(.dry_runs[]; type != "object" or (.project | type) != "string" or (.result | text | not))
           then "proposal \($n): dry_runs must be a list of a project and its result"
           elif .kind == "baseline-check" and ([.dry_runs[].project] | sort) != ($projects | sort)
           then "proposal \($n): a new baseline check needs one adoption dry run for each project: \($projects | join(", "))"
           else empty end)
        end),
      (.declined | to_entries[] | (.key + 1) as $n | .value |
        if type != "object" or (.inputs | type) != "array" or (.inputs | length) == 0 or (.why | text | not)
        then "declined \($n): it must name its inputs and say why" else empty end),
      (([.proposals[]?.inputs[]?]) as $proposed | ([.declined[]?.inputs[]?]) as $declined
        | (($proposed + $declined) | map(select(IN($ids[]) | not)) | unique[] | "\(tostring) is not an input"),
          ($ids[] | select(IN($proposed[]) | not) | select(IN($declined[]) | not) | "\(.) is neither proposed from nor declined"),
          ($ids[] | select(IN($proposed[])) | select(IN($declined[])) | "\(.) is both proposed from and declined")),
      (if (.proposals | length) != $commits
       then "\(.proposals | length) proposals, but the model made \($commits) commits: one commit per proposal" else empty end)
    end
' "$outcome" 2>&1)" || die "the outcome is not JSON: $problems"
[[ -z "$problems" ]] || die "the outcome won't be posted:"$'\n'"$problems"


jq -r --slurpfile inputs "$inputs" --arg since "$since" --arg until "$until" --arg run "$run_url" "$defs"'
  def plural($n; $word): "\($n) \($word)\(if $n == 1 then "" else "s" end)";
  def indented: safe | sub("^\\s+"; "") | sub("\\s+$"; "") | split("\n") | map(if test("\\S") then "   " + . else "" end) | join("\n");
  def what: {finding: "a finding marked \"no standard yet\"", reply: "a reply by the human after a review report",
    review: "a review by the human", "review-comment": "a comment by the human on a line"}[.kind];
  ($inputs[0] | map({key: .id, value: .}) | from_entries) as $by
  # Model-free: the input'"'"'s id, what it is and where, linking GitHub'"'"'s URL.
  | def link: $by[.] as $i | "[\(.), \($i | what) on \($i.project) PR \($i.pr)](\($i.url))";
  "<!-- studio:sharpen-covered-until \($until) -->",
  "## Sharpen",
  "",
  (.summary | safe | sub("^\\s+"; "") | sub("\\s+$"; "")),
  "",
  "Covers what the human and the studio app wrote on the projects'"'"' PRs after \(if $since == "" then "the start" else $since end) and up to \($until): \(plural($inputs[0] | length; "input")), \(plural(.proposals | length; "proposal")), one commit each, in order. Drop a commit to drop its proposal.",
  (if (.proposals | length) > 0 then
     "", "### Proposals", "",
     (.proposals[] |
       "1. **\(heading)**",
       (.why | indented),
       "",
       "   From: \(.inputs | map(link) | join("; "))",
       (if (.dry_runs | length) > 0 then
          "", "   Adoption dry run:", "", (.dry_runs[] | "   - \(.project | oneline): \(.result | oneline)")
        else empty end),
       "")
   else empty end),
  (if (.declined | length) > 0 then
     "### Declined", "",
     (.declined[] | "- \(.inputs | map(link) | join("; ")): \(.why | oneline)"),
     ""
   else empty end),
  "Opened by the [sharpen run](\($run)). The model wrote the summary, the proposals and the reasons; a model-free step opened this PR. Its first line records what it covered: the next run gathers from there, whether this PR is merged or closed."
' "$outcome" >"$body"

jq -r "$defs"'
  .proposals[] | heading
' "$outcome" >"$messages"

echo "proposals=$(jq '.proposals | length' "$outcome")"
