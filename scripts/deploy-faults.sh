#!/usr/bin/env bash
#
# Proves that the step scripts of the studio's deploy workflows, prod.yml,
# preview.yml and destroy.yml, pass what they should and fail what they must.
#
# Each case takes one step's `run: |` script straight from its workflow and
# runs it as GitHub runs it, `bash -eo pipefail`, in a small project. Alchemy
# is a stand-in `pnpm` that prints the state-store output the case gives it,
# the production URL is a local test server answering as the case says, and
# `sleep` returns at once. A case `allow_*` must exit 0; any other case must
# exit 1. Either way the step's output must contain the case's $expected.
#
# Usage: scripts/deploy-faults.sh [case ...]   (default: every case)

set -euo pipefail

studio_root="$(cd "$(dirname "$0")/.." && pwd)"
workflows="$studio_root/.github/workflows"
work="$(mktemp -d "${TMPDIR:-/tmp}/deploy-faults.XXXXXX")"
server_pid=""
# The server dies of the kill, so its wait fails: `|| true` keeps set -e
# from making that the script's exit status.
trap 'if [[ -n "$server_pid" ]]; then kill "$server_pid" 2>/dev/null; wait "$server_pid" 2>/dev/null || true; fi; rm -rf "$work"' EXIT

cases=(
  allow_prod_output allow_prod_output_without_version prod_output_without_url
  prod_state_unreadable
  allow_smoke_current allow_smoke_after_commit_before smoke_commit_before_forever
  smoke_without_commit smoke_no_commit_expected
  smoke_version_503 smoke_version_not_json smoke_root_503 smoke_not_listening
  allow_preview_output allow_preview_without_url
  allow_destroyed destroy_stage_still_there destroy_store_unreadable
)

# ── The stand-ins ──────────────────────────────────────────────────────────

mkdir -p "$work/bin" "$work/project"
printf '{ "name": "demo" }\n' >"$work/project/package.json"

# Alchemy: every `pnpm exec alchemy …` prints $ALCHEMY_OUTPUT and exits with
# $ALCHEMY_STATUS.
cat >"$work/bin/pnpm" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$ALCHEMY_OUTPUT"
exit "${ALCHEMY_STATUS:-0}"
EOF
printf '#!/usr/bin/env bash\n' >"$work/bin/sleep"
chmod +x "$work/bin/pnpm" "$work/bin/sleep"

# The production URL. Each request reads $work/site.json: `commits`, the
# commits /api/version answers in turn (the last one for good), each beside a
# version id, `version_status`, `version_body` in place of that JSON, and
# `root_status` for /.
cat >"$work/site.py" <<'EOF'
import http.server, json, sys
config_path, port_path = sys.argv[1], sys.argv[2]
answered = 0
class Site(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        global answered
        with open(config_path) as f:
            site = json.load(f)
        if self.path == "/api/version":
            commits = site.get("commits", ["none"])
            commit = commits[min(answered, len(commits) - 1)]
            answered += 1
            status = site.get("version_status", 200)
            body = site.get("version_body") or json.dumps({"id": "version-" + str(answered), "commit": commit})
        else:
            status, body = site.get("root_status", 200), "<div id=\"root\"></div>"
        self.send_response(status)
        self.end_headers()
        self.wfile.write(body.encode())
    def log_message(self, *args):
        pass
server = http.server.HTTPServer(("127.0.0.1", 0), Site)
with open(port_path, "w") as f:
    f.write(str(server.server_port))
server.serve_forever()
EOF
# site JSON: what the production URL answers from now on, counted afresh.
site() {
  printf '%s\n' "$1" >"$work/site.json"
  if [[ -n "$server_pid" ]]; then
    kill "$server_pid"
    wait "$server_pid" 2>/dev/null || true
  fi
  rm -f "$work/port"
  python3 -I "$work/site.py" "$work/site.json" "$work/port" &
  server_pid=$!
  for _ in $(seq 1 50); do [[ -s "$work/port" ]] && break; /bin/sleep 0.1; done
  site="http://127.0.0.1:$(cat "$work/port")"
}

# A stack output as `alchemy state read` prints it: JSON, two-space indented.
output_with() {
  local fields="$1"
  printf '{\n%s\n}' "$fields"
}
URL_LINE='  "url": "https://demo-website-prod-abc.demo.workers.dev",'
VERSION_LINE='  "versionId": "v2"'

# ── The step under test ────────────────────────────────────────────────────

# step_script WORKFLOW STEP: the step's `run: |` block, unindented.
step_script() {
  awk -v step="$2" '
    !found && $0 ~ "^ *- name: " step "$" { found = 1; next }
    found && !inrun && /^ *- / { exit }
    found && !inrun && /^ *run: \|$/ { inrun = 1; match($0, /^ */); indent = RLENGTH + 2; next }
    inrun && /[^ ]/ { match($0, /^ */); if (RLENGTH < indent) exit }
    inrun { print substr($0, indent + 1) }
  ' "$workflows/$1"
}

# ── The cases ──────────────────────────────────────────────────────────────
# Each sets $workflow and $step, what Alchemy prints ($ALCHEMY_OUTPUT,
# $ALCHEMY_STATUS) or what the site answers, any step env, and $expected.

prod_url() { workflow=prod.yml step='Production URL'; }

case_allow_prod_output() {
  prod_url
  ALCHEMY_OUTPUT="$(output_with "$URL_LINE"$'\n'"$VERSION_LINE")"
  expected='url=https://demo-website-prod-abc.demo.workers.dev'
}
# The template's output has no versionId any more: the smoke check waits for
# the commit instead.
case_allow_prod_output_without_version() {
  prod_url
  ALCHEMY_OUTPUT="$(output_with "${URL_LINE%,}")"
  expected='url=https://demo-website-prod-abc.demo.workers.dev'
}
case_prod_output_without_url() {
  prod_url
  ALCHEMY_OUTPUT="$(output_with "$VERSION_LINE")"
  expected='needs a url'
}
case_prod_state_unreadable() {
  prod_url
  ALCHEMY_OUTPUT='Error: path does not exist: demo/prod/output'
  ALCHEMY_STATUS=1
  expected='needs a url'
}

# The smoke check against the site, expecting commit c2, STUDIO_COMMIT.
smoke() {
  workflow=prod.yml step='Smoke check'
  site "$1"
  URL="$site"
}

case_allow_smoke_current() {
  smoke '{"commits": ["c2"]}'
  expected='answers commit c2, and HTTP 200'
}
# Right after a deploy the version before can still answer.
case_allow_smoke_after_commit_before() {
  smoke '{"commits": ["c1", "c1", "c2"]}'
  expected='Attempt 2: HTTP 200, commit c1'
}
case_smoke_commit_before_forever() {
  smoke '{"commits": ["c1"]}'
  expected='never commit c2'
}
# A project whose /api/version answers only the version id, as before #79.
case_smoke_without_commit() {
  smoke '{"commits": ["c2"], "version_body": "{\"id\": \"v2\"}"}'
  expected='commit none: never commit c2'
}
# With no commit to wait for, a site answering none would pass.
case_smoke_no_commit_expected() {
  smoke '{"version_body": "<!doctype html>"}'
  STUDIO_COMMIT=''
  expected='No commit to wait for'
}
case_smoke_version_503() {
  smoke '{"commits": ["c2"], "version_status": 503}'
  expected='answered HTTP 503'
}
# A project without /api/version: its assets answer instead.
case_smoke_version_not_json() {
  smoke '{"version_body": "<!doctype html>"}'
  expected='HTTP 200, commit none'
}
case_smoke_root_503() {
  smoke '{"commits": ["c2"], "root_status": 503}'
  expected='answers commit c2, but HTTP 503'
}
case_smoke_not_listening() {
  smoke '{"commits": ["c2"]}'
  URL='http://127.0.0.1:9'
  expected='HTTP 000, commit none'
}

preview_url() { workflow=preview.yml step='Preview URL'; }

case_allow_preview_output() {
  preview_url
  ALCHEMY_OUTPUT="$(output_with "${URL_LINE%,}")"
  expected='url=https://demo-website-prod-abc.demo.workers.dev'
}
# A failing preview may have no url, and the step still passes.
case_allow_preview_without_url() {
  preview_url
  ALCHEMY_OUTPUT='Error: path does not exist: demo/pr-1/output'
  ALCHEMY_STATUS=1
  expected='::warning::No url'
}

read_back() { workflow=destroy.yml step='Read back'; }

case_allow_destroyed() {
  read_back
  ALCHEMY_OUTPUT='Error: path does not exist: demo/pr-1'
  ALCHEMY_STATUS=1
  expected='demo/pr-1 is gone'
}
case_destroy_stage_still_there() {
  read_back
  ALCHEMY_OUTPUT='demo/pr-1/Website'
  expected='is still in the preview account'
}
case_destroy_store_unreadable() {
  read_back
  ALCHEMY_OUTPUT='Error: 401 Unauthorized'
  ALCHEMY_STATUS=1
  expected="Couldn't read the preview account's state store back"
}

# ── Running them ───────────────────────────────────────────────────────────

indent() { sed 's/^/       /'; }

selected=("$@")
[[ ${#selected[@]} -eq 0 ]] && selected=("${cases[@]}")

wrong=0
for name in "${selected[@]}"; do
  # STUDIO_COMMIT as prod.yml's job env sets it, to the commit deployed.
  workflow="" step="" expected="" URL="" STUDIO_COMMIT=c2
  ALCHEMY_OUTPUT="" ALCHEMY_STATUS=0
  "case_$name"

  script="$work/step.sh"
  step_script "$workflow" "$step" >"$script"
  if [[ ! -s "$script" ]]; then
    echo "WRONG  $name: no \`run: |\` step named '$step' in $workflow"
    wrong=1
    continue
  fi

  : >"$work/github-output"
  : >"$work/step-summary"
  status=0
  output="$(cd "$work/project" && env PATH="$work/bin:$PATH" \
    ALCHEMY_OUTPUT="$ALCHEMY_OUTPUT" ALCHEMY_STATUS="$ALCHEMY_STATUS" \
    URL="$URL" STUDIO_COMMIT="$STUDIO_COMMIT" STAGE=pr-1 \
    GITHUB_OUTPUT="$work/github-output" GITHUB_STEP_SUMMARY="$work/step-summary" \
    bash --noprofile --norc -eo pipefail "$script" 2>&1)" || status=$?
  output+=$'\n'"$(cat "$work/github-output")"

  if [[ "$name" == allow_* ]] && ((status != 0)); then
    echo "WRONG  $name: the step failed (exit $status):"
    indent <<<"$output"
    wrong=1
  elif [[ "$name" != allow_* ]] && ((status != 1)); then
    echo "WRONG  $name: the step exited $status, not 1:"
    indent <<<"$output"
    wrong=1
  elif [[ "$output" != *"$expected"* ]]; then
    echo "WRONG  $name: the step's output doesn't contain '$expected':"
    indent <<<"$output"
    wrong=1
  else
    echo "ok     $name"
  fi
done

exit $wrong
