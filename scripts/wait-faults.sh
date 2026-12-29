#!/usr/bin/env bash
#
# Proves that scripts/wait-for-runs.sh reports a commit's CI as it is: what it
# prints, and the exit code it gives. A case `allow_*` must exit 0; any other
# must exit 1. Either way the output must have a line starting with each line
# of $expected, and must not contain any line of $unexpected.
#
# Each case writes the GitHub API's answers as JSON files; a fake `gh` on the
# PATH serves them, applying the script's own -q filters with jq, so the
# filters are tested too.
#
# Usage: scripts/wait-faults.sh [case ...]   (default: every case)

set -euo pipefail

studio_root="$(cd "$(dirname "$0")/.." && pwd)"
wait_script="$studio_root/scripts/wait-for-runs.sh"
work="$(mktemp -d "${TMPDIR:-/tmp}/wait-faults.XXXXXX")"
trap 'rm -rf "$work"' EXIT

REPO=Reweavers/scratch
SHA=62be480281d2b5e2c5bb231a15be621afdabd771

cases=(
  allow_all_green allow_skipped_and_neutral
  api_check_failed run_failed_with_annotations run_failed_only_exit_code
  allow_comment_run_left_out allow_gate_notices allow_notice_name_quoted_and_read_failed
)

# ── The fake gh ────────────────────────────────────────────────────────────
# It answers from $FAKE: runs.json, checks.json, jobs-ID.json,
# annotations-ID.json and check-ID.json.

mkdir -p "$work/bin"
cat >"$work/bin/gh" <<'GH'
#!/usr/bin/env bash
set -euo pipefail
q='.' args=()
while (($#)); do
  case "$1" in
    -q) q="$2"; shift 2 ;;
    -R) shift 2 ;;
    *) args+=("$1"); shift ;;
  esac
done
case "${args[*]}" in
  'run list'*) file=runs.json ;;
  'run view '*) file="jobs-${args[2]}.json" ;;
  api\ repos/*/commits/*/check-runs*) file=checks.json ;;
  api\ repos/*/check-runs/*/annotations) id="${args[1]%/annotations}"; file="annotations-${id##*/}.json" ;;
  api\ repos/*/check-runs/*) file="check-${args[1]##*/}.json" ;;
  api\ repos/*/commits/*) echo "{\"sha\": \"${args[1]##*/}\"}" | jq -r "$q"; exit ;;
  *) echo "fake gh: no answer for: ${args[*]}" >&2; exit 1 ;;
esac
jq -r "$q" "$FAKE/$file"
GH
chmod +x "$work/bin/gh"

# ── Helpers for building a case ────────────────────────────────────────────

# run ID NAME CONCLUSION [EVENT]: one workflow run's JSON, completed.
run() {
  jq -cn --argjson id "$1" --arg name "$2" --arg conclusion "$3" --arg event "${4:-pull_request}" \
    '{databaseId: $id, workflowName: $name, event: $event, status: "completed",
      conclusion: $conclusion, url: "https://github.com/\("'"$REPO"'")/actions/runs/\($id)"}'
}
# check ID NAME APP CONCLUSION [ANNOTATIONS] [RUN]: one check run's JSON. An
# Actions job's url is under its run, 10 by default; any other app's is the
# check run's own.
check() {
  jq -cn --argjson id "$1" --arg name "$2" --arg app "$3" --arg conclusion "$4" --argjson n "${5:-0}" \
    --argjson run "${6:-10}" \
    '{id: $id, name: $name, app: {slug: $app}, status: "completed", conclusion: $conclusion,
      output: {annotations_count: $n},
      html_url: (if $app == "github-actions" then "https://github.com/\("'"$REPO"'")/actions/runs/\($run)/job/\($id)"
                 else "https://github.com/\("'"$REPO"'")/runs/\($id)" end)}'
}
runs() { jq -s '.' >"$FAKE/runs.json"; }
checks() { jq -s '{check_runs: .}' >"$FAKE/checks.json"; }
# annotations JOB MESSAGE ...: a job's failure annotations.
annotations() {
  local job="$1"
  shift
  printf '%s\n' "$@" | jq -R '{annotation_level: "failure", message: .}' | jq -s '.' >"$FAKE/annotations-$job.json"
}

# ── Cases ──────────────────────────────────────────────────────────────────

case_allow_all_green() {
  { run 10 pr success; run 11 'CodeQL' success; } | runs
  { check 100 'checks / pnpm check' github-actions success; check 101 CodeQL github-advanced-security success; } | checks
  expected='success    pr (pull_request)
success    CodeQL (github-advanced-security)'
}

case_allow_skipped_and_neutral() {
  { run 10 pr success; run 11 destroy skipped; } | runs
  check 101 'automated review' reweavers-studio neutral | checks
  expected='skipped    destroy (pull_request)
neutral    automated review (reweavers-studio)'
}

# The review's post job makes `automated review` with the API: no workflow
# run reports it, and its run succeeds.
case_api_check_failed() {
  run 10 pr success | runs
  { check 100 'review / post' github-actions success; check 101 'automated review' reweavers-studio failure; } | checks
  echo '{"output": {"title": "2 blocking of 3 findings"}}' >"$FAKE/check-101.json"
  expected='failure    automated review (reweavers-studio)
    2 blocking of 3 findings'
  unexpected='review / post'
}

case_run_failed_with_annotations() {
  run 10 pr failure | runs
  echo '[]' | jq '{check_runs: .}' >"$FAKE/checks.json"
  echo '{"jobs": [{"databaseId": 200, "name": "review / harness", "conclusion": "failure"},
                  {"databaseId": 201, "name": "checks / pnpm check", "conclusion": "success"}]}' >"$FAKE/jobs-10.json"
  annotations 200 'Process completed with exit code 1.' 'Claude did not return structured_output.' 'Claude did not return structured_output.'
  expected='failure    pr (pull_request)
    review / harness:
      Claude did not return structured_output.'
  unexpected='Process completed
checks / pnpm check'
}

# A job that only exits non-zero still names why it failed.
case_run_failed_only_exit_code() {
  run 10 pr failure | runs
  echo '[]' | jq '{check_runs: .}' >"$FAKE/checks.json"
  echo '{"jobs": [{"databaseId": 200, "name": "checks / pnpm check", "conclusion": "failure"}]}' >"$FAKE/jobs-10.json"
  annotations 200 'Process completed with exit code 1.'
  expected='    checks / pnpm check:
      Process completed with exit code 1.'
}

# Each gate's decision, written as a notice, shows under its job; a job
# whose only annotations are warnings or failures adds no notice line.
case_allow_gate_notices() {
  run 10 pr success | runs
  { check 100 'rework / gate' github-actions success 1; check 101 'checks / pnpm check' github-actions success 1
    check 102 'review / post' github-actions success; check 103 'automated review' reweavers-studio success 1; } | checks
  echo '[{"annotation_level": "notice", "title": "Rework gate", "message": "run: automated review failed on abc1234: rework round 4."}]' >"$FAKE/annotations-100.json"
  echo '[{"annotation_level": "warning", "title": "", "message": "Node 20 is deprecated."}]' >"$FAKE/annotations-101.json"
  expected='success    pr (pull_request)
notice     rework / gate  Rework gate: run: automated review failed on abc1234: rework round 4.'
  unexpected='Node 20
checks / pnpm check
automated review  
could not read'
}

# A job name with quotes and a jq interpolation stays text; and a notice
# read that fails is said even when a later read succeeds.
case_allow_notice_name_quoted_and_read_failed() {
  run 10 pr success | runs
  { check 100 'earlier / job' github-actions success 1; check 101 'odd "job" \(1)' github-actions success 1; } | checks
  echo '[{"annotation_level": "notice", "title": "Gate", "message": "skip: fine."}]' >"$FAKE/annotations-101.json"
  expected='notice     odd "job" \(1)  Gate: skip: fine.
(could not read the jobs'"'"' notices)'
}

# A `/review` comment's run belongs to the default branch's latest commit,
# but it checks a PR: its failure and its gate's notice are the PR's, not
# this commit's.
case_allow_comment_run_left_out() {
  { run 10 main success push; run 11 comment failure issue_comment; } | runs
  check 110 'review / gate' github-actions success 1 11 | checks
  echo '[{"annotation_level": "notice", "title": "Review gate", "message": "review: another PR."}]' >"$FAKE/annotations-110.json"
  expected='success    main (push)'
  unexpected='comment (issue_comment)
Review gate'
}

# ── Running the cases ──────────────────────────────────────────────────────

indent() { sed 's/^/       /'; }
# starts_a_line TEXT: some line of $output starts with TEXT.
starts_a_line() {
  local out
  while IFS= read -r out; do [[ "$out" != "$1"* ]] || return 0; done <<<"$output"
  return 1
}

if (($#)); then cases=("$@"); fi
wrong=0
for name in "${cases[@]}"; do
  export FAKE="$work/case-$name"
  mkdir -p "$FAKE"
  expected='' unexpected=''
  "case_$name"
  status=0
  output="$(PATH="$work/bin:$PATH" WAIT_FOR_RUNS_POLL=0 bash "$wait_script" "$REPO" "$SHA" 2>&1)" || status=$?
  want=1
  [[ "$name" != allow_* ]] || want=0
  problems=()
  ((status == want)) || problems+=("it exited $status, not $want")
  while IFS= read -r line; do
    [[ -z "$line" ]] || starts_a_line "$line" || problems+=("no line: $line")
  done <<<"$expected"
  while IFS= read -r text; do
    [[ -z "$text" ]] || ! grep -qF -- "$text" <<<"$output" || problems+=("it printed: $text")
  done <<<"$unexpected"
  if ((${#problems[@]} == 0)); then
    echo "ok     $name"
  else
    echo "WRONG  $name:"
    { printf '%s\n' "${problems[@]}"; echo "output:"; indent <<<"$output"; } | indent
    wrong=1
  fi
done

exit $wrong
