#!/usr/bin/env bash
#
# The implementer's posting step, the text half: from the harness step's
# outcome file, the agent PR's body or the questions comment on the issue.
# Model-free, and it posts nothing: the workflow does that.
#
# Usage:
#   scripts/implementer-post.sh --outcome FILE --issue N \
#     --checks passed|failed --run-url URL --text OUT
#
# The outcome file is the harness step's structured output
# (tasks/implementer/outcome.schema.json):
#   { "outcome": "built" | "needs-info", "summary": "…",
#     "unsure": ["…"], "questions": ["…"] }
# --checks says whether `pnpm check` passed on the branch; `needs-info`,
# which builds nothing, ignores it.
#
# On `built`, OUT is the PR's body: "Closes #N", the model's summary and
# what it was unsure about. A PR whose checks failed opens as a draft for
# the human. On `needs-info`, OUT is the comment that asks the model's
# questions on the issue. The model wrote the text: it can't mention anyone,
# carry HTML (so no forged hidden marker), or link an issue, so it can't
# close one either.
#
# Prints, for $GITHUB_OUTPUT:
#   outcome=built|needs-info
#   draft=true|false   (on built)
# An outcome file it won't post from exits 1 with the reason, and writes
# nothing.

set -euo pipefail

die() { printf 'error: %s\n' "$1" >&2; exit 1; }

outcome="" issue="" checks="" run_url="" text=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --outcome) outcome="$2" ;;
    --issue) issue="$2" ;;
    --checks) checks="$2" ;;
    --run-url) run_url="$2" ;;
    --text) text="$2" ;;
    *) die "unknown argument: $1" ;;
  esac
  shift 2 || die "$1 needs a value"
done
[[ -f "$outcome" && "$issue" =~ ^[0-9]+$ && -n "$text" ]] || die "usage: see the comment at the top of $0"

[[ "$checks" == passed || "$checks" == failed ]] || die "--checks must be passed or failed, not '$checks'"

jq -e '
  def text: type == "string" and test("\\S");
  type == "object"
  and (.outcome == "built" or .outcome == "needs-info")
  and (.summary | text)
  and (.unsure | type == "array" and all(text))
  and (.questions | type == "array" and all(text))
  and (.outcome == "built" or (.questions | length > 0))
' "$outcome" >/dev/null 2>&1 ||
  die "the outcome file isn't an outcome: built or needs-info, a summary, unsure and questions as lists of text, and needs-info with a question"

kind="$(jq -r .outcome "$outcome")"
draft=false
[[ "$kind" == built && "$checks" == failed ]] && draft=true

jq -r --arg issue "$issue" --arg draft "$draft" --arg run "$run_url" '
  # The model wrote this text: no HTML, so no forged marker; no @mentions;
  # no issue reference, as #n, GH-n or an issue or PR URL, so it links and
  # closes none.
  def safe: gsub("\r"; "") | gsub("<"; "&lt;") | gsub("@(?<w>[A-Za-z0-9])"; "@​\(.w)")
    | gsub("(?<r>#|\\b[Gg][Hh]-|/issues/|/pull/)(?<d>[0-9])"; "\(.r)​\(.d)");
  def oneline: safe | gsub("\\s+"; " ") | sub("^ "; "") | sub(" $"; "");
  if .outcome == "built" then
    "Closes #\($issue)",
    "",
    (.summary | safe),
    (if (.unsure | length) > 0 then "", "**Unsure about:**", "", (.unsure[] | "- \(oneline)") else empty end),
    "",
    (if $draft == "true" then
      "`pnpm check` failed on this branch, so this is a draft for the human, labelled `ready-for-human`. Automated review skips it.", ""
     else empty end),
    "Opened by the [implementer](\($run)) for #\($issue). The model wrote the summary above; a model-free step posted it."
  else
    "The implementer can'"'"'t build this ticket as it stands, so it opened no PR.",
    "",
    (.summary | safe),
    "",
    (.questions | to_entries[] | "\(.key + 1). \(.value | oneline)"),
    "",
    "Answer here, then apply `ready-for-agent` again. Asked by the [implementer](\($run))."
  end
' "$outcome" >"$text"

echo "outcome=$kind"
[[ "$kind" == built ]] && echo "draft=$draft"
exit 0
