#!/usr/bin/env bash
#
# The setup script: creates a project from the project template and applies
# the settings every project has, then reads them back.
#
# Usage:
#   scripts/setup-project.sh <name>             create <org>/<name> if missing, apply, read back
#   scripts/setup-project.sh --check <name>     read back only: ok or WRONG per setting
#   scripts/setup-project.sh --labels [name...] the template's labels onto these
#                                               projects (default: every project)
#
# Re-running it on an existing project re-applies every setting and pushes
# nothing. A project is a repo in the organisation whose default branch holds
# the stamp file. ORG overrides the organisation (default: the studio repo's).
#
# Needs gh logged in as an organisation owner with the repo, workflow and
# admin:org scopes, plus git and jq.

# `test && ok || bad` reads fine here: ok never fails.
# shellcheck disable=SC2015

set -euo pipefail

studio_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$studio_root"

studio_slug="$(gh repo view --json nameWithOwner --jq .nameWithOwner)"
ORG="${ORG:-${studio_slug%%/*}}"

# The required check, `<caller job> / <studio job>`: the `checks` job of
# template/.github/workflows/pr.yml, and the `pnpm check` job of
# .github/workflows/checks.yml. Rename either and this must follow.
REQUIRED_CHECK='checks / pnpm check'
GITHUB_ACTIONS_APP_ID=15368 # the check must come from GitHub Actions
RULESET='main-requires-checks'
STAMP='.github/studio-stamp.json'
LOOSE_ENDS_LABEL='studio-loose-ends'

wrong=0
ok() { printf 'ok     %s\n' "$1"; }
bad() { printf 'WRONG  %s\n' "$1"; wrong=1; }
say() { printf '\n── %s\n' "$1"; }
die() { printf 'error: %s\n' "$1" >&2; exit 1; }

# The studio commit a new project follows: main as GitHub has it.
studio_main() {
  git fetch -q origin main
  git rev-parse origin/main
}

# labels_json COMMIT: the template's label list at that studio commit.
labels_json() { git show "$1:template/.github/labels.json"; }

# ── Apply ──────────────────────────────────────────────────────────────────

create_repo() {
  local repo="$1" commit="$2"
  if gh repo view "$repo" >/dev/null 2>&1; then
    if [[ "$(gh repo view "$repo" --json isEmpty --jq .isEmpty)" != true ]]; then
      echo "$repo exists: pushing nothing, re-applying settings."
      return
    fi
    echo "$repo exists but is empty, as a failed push leaves it: pushing the template."
  else
    if [[ -t 0 ]]; then
      read -r -p "Create the PUBLIC repo $repo from the template at ${commit:0:7}? [y/N] " reply
      [[ "$reply" =~ ^[Yy] ]] || die "not created"
    fi
    gh repo create "$repo" --public \
      --description "A project of the studio, created from its project template."
  fi
  # Global, not local: the EXIT trap runs after this function has returned.
  work="$(mktemp -d)"
  trap 'rm -rf "${work:-}"' EXIT
  git archive "$commit" template | tar -x -C "$work" --strip-components=1
  jq -n --arg studio "$studio_slug" --arg commit "$commit" \
    '{studio: $studio, commit: $commit}' >"$work/$STAMP"
  (
    cd "$work"
    git init -q -b main
    git add -A
    git commit -q -m "Create from the studio's project template at ${commit:0:7}"
    git push -q "https://github.com/$repo.git" main
  )
  echo "Pushed the template at ${commit:0:7} to $repo."
}

apply_settings() {
  local repo="$1"
  gh api -X PATCH "repos/$repo" -f pull_request_creation_policy=collaborators_only \
    -F delete_branch_on_merge=true >/dev/null
  echo "PRs: collaborators only."

  # Issues' "Collaborators only" has no API: the human sets it.
  echo "Issues' 'Collaborators only' has no API. Set it by hand:"
  echo "  https://github.com/$repo/settings → Features → Issues → Collaborators only"
  if [[ -t 0 ]]; then
    read -r -p "Press Enter once it says 'Collaborators only'… " _
  fi
}

apply_ruleset() {
  local repo="$1" body id
  body="$(jq -n --arg name "$RULESET" --arg check "$REQUIRED_CHECK" \
    --argjson app "$GITHUB_ACTIONS_APP_ID" '{
      name: $name, target: "branch", enforcement: "active",
      conditions: {ref_name: {include: ["~DEFAULT_BRANCH"], exclude: []}},
      bypass_actors: [],
      rules: [
        {type: "deletion"},
        {type: "non_fast_forward"},
        {type: "pull_request", parameters: {
          required_approving_review_count: 0, dismiss_stale_reviews_on_push: false,
          require_code_owner_review: false, require_last_push_approval: false,
          required_review_thread_resolution: false}},
        {type: "required_status_checks", parameters: {
          strict_required_status_checks_policy: false,
          do_not_enforce_on_create: false,
          required_status_checks: [{context: $check, integration_id: $app}]}}
      ]}')"
  id="$(gh api "repos/$repo/rulesets" --jq ".[] | select(.name == \"$RULESET\") | .id")"
  if [[ -n "$id" ]]; then
    gh api -X PUT "repos/$repo/rulesets/$id" --input - <<<"$body" >/dev/null
  else
    gh api -X POST "repos/$repo/rulesets" --input - <<<"$body" >/dev/null
  fi
  echo "Ruleset $RULESET: PRs only, '$REQUIRED_CHECK' required, no bypass."
}

apply_environments() {
  local repo="$1" policy
  gh api -X PUT "repos/$repo/environments/preview" >/dev/null
  gh api -X PUT "repos/$repo/environments/production" --input - >/dev/null <<'JSON'
{"deployment_branch_policy": {"protected_branches": false, "custom_branch_policies": true}}
JSON
  # Exactly one branch policy: main.
  while read -r policy; do
    [[ -n "$policy" ]] || continue
    gh api -X DELETE "repos/$repo/environments/production/deployment-branch-policies/$policy" >/dev/null
  done < <(gh api "repos/$repo/environments/production/deployment-branch-policies" \
    --jq '.branch_policies[] | select(.name != "main" or .type != "branch") | .id')
  if ! gh api "repos/$repo/environments/production/deployment-branch-policies" \
    --jq '.branch_policies[] | select(.name == "main" and .type == "branch") | .id' | grep . >/dev/null; then
    gh api -X POST "repos/$repo/environments/production/deployment-branch-policies" \
      -f name=main -f type=branch >/dev/null
  fi
  echo "Environments: preview; production, deployable from main only."
}

# The studio app's installation, as JSON, matched by the Client ID that wiring
# step 1 stored as an organisation variable.
studio_installation() {
  local client_id
  client_id="$(gh variable get STUDIO_APP_CLIENT_ID --org "$ORG")"
  gh api "orgs/$ORG/installations" --paginate \
    --jq ".installations[] | select(.client_id == \"$client_id\")"
}

apply_app_access() {
  local repo="$1" installation repo_id
  installation="$(studio_installation)"
  [[ -n "$installation" ]] || die "the studio app isn't installed on $ORG"
  if [[ "$(jq -r .repository_selection <<<"$installation")" == all ]]; then
    echo "Studio app: installed on all repositories, which includes $repo."
    return
  fi
  repo_id="$(gh api "repos/$repo" --jq .id)"
  gh api -X PUT "user/installations/$(jq -r .id <<<"$installation")/repositories/$repo_id" >/dev/null
  echo "Studio app: $repo added to its installation."
}

# apply_labels REPO COMMIT: create or update each label in the template's list.
# Labels the list doesn't name are left alone.
apply_labels() {
  local repo="$1" commit="$2" name color description
  while IFS=$'\t' read -r name color description; do
    gh label create "$name" -R "$repo" --color "$color" --description "$description" --force >/dev/null
  done < <(labels_json "$commit" | jq -r '.[] | [.name, .color, .description] | @tsv')
  echo "Labels: $(labels_json "$commit" | jq -r '[.[].name] | join(", ")')."
}

apply_studio_label() {
  if gh label list -R "$studio_slug" --json name --jq '.[].name' --limit 500 |
    grep -x "$LOOSE_ENDS_LABEL" >/dev/null; then
    return
  fi
  gh label create "$LOOSE_ENDS_LABEL" -R "$studio_slug" --color ededed \
    --description "The one issue listing every loose end" >/dev/null
  echo "Created $LOOSE_ENDS_LABEL in $studio_slug."
}

# Dependabot alerts on and security updates off: the organisation's enforced
# configuration should already have done both.
apply_dependabot() {
  local repo="$1"
  gh api -X PUT "repos/$repo/vulnerability-alerts" >/dev/null 2>&1 || true
  if [[ "$(gh api "repos/$repo/automated-security-fixes" --jq .enabled 2>/dev/null)" == true ]]; then
    gh api -X DELETE "repos/$repo/automated-security-fixes" >/dev/null 2>&1 || true
  fi
}

# ── Read back ──────────────────────────────────────────────────────────────

check_project() {
  local repo="$1" json stamp commit labels want want_labels have rules ruleset
  echo "Reading back $repo:"
  if ! json="$(gh api "repos/$repo" 2>/dev/null)"; then
    bad "$repo doesn't exist"
    return
  fi
  [[ "$(jq -r .visibility <<<"$json")" == public ]] && ok "public" || bad "not public"
  [[ "$(jq -r .pull_request_creation_policy <<<"$json")" == collaborators_only ]] &&
    ok "PRs: collaborators only" || bad "PRs aren't collaborators only"
  echo "-      Issues' 'Collaborators only' has no API to read it back"

  # Stamp: on the default branch, naming a commit on the studio's main.
  git fetch -q origin main
  if stamp="$(gh api -H 'Accept: application/vnd.github.raw' "repos/$repo/contents/$STAMP" 2>/dev/null)"; then
    commit="$(jq -r .commit <<<"$stamp")"
    if [[ "$(jq -r .studio <<<"$stamp")" == "$studio_slug" ]] &&
      [[ "$(gh api "repos/$studio_slug/compare/$commit...main" --jq .status 2>/dev/null)" =~ ^(ahead|identical)$ ]]; then
      ok "stamp: follows $studio_slug at ${commit:0:7}"
    else
      bad "stamp doesn't name a commit on $studio_slug's main: $stamp"
    fi
  else
    bad "no stamp file $STAMP"
    commit="$(studio_main)"
  fi

  # Ruleset: active on the default branch, PRs only, the one required check
  # from GitHub Actions, nobody bypasses.
  ruleset="$(gh api "repos/$repo/rulesets" --jq ".[] | select(.name == \"$RULESET\") | .id" || true)"
  if [[ -z "$ruleset" ]]; then
    bad "no ruleset $RULESET"
  else
    rules="$(gh api "repos/$repo/rulesets/$ruleset" || echo '{}')"
    jq -e --arg check "$REQUIRED_CHECK" --argjson app "$GITHUB_ACTIONS_APP_ID" '
      .enforcement == "active"
      and .conditions.ref_name.include == ["~DEFAULT_BRANCH"]
      and (.bypass_actors | length) == 0
      and ([.rules[].type] | contains(["deletion", "non_fast_forward", "pull_request", "required_status_checks"]))
      and ([.rules[] | select(.type == "required_status_checks") | .parameters.required_status_checks[]]
           == [{context: $check, integration_id: $app}])' <<<"$rules" >/dev/null &&
      ok "ruleset: PRs only, requires '$REQUIRED_CHECK', no bypass" ||
      bad "ruleset $RULESET isn't as applied: $(jq -c '{enforcement, bypass_actors, rules}' <<<"$rules")"
  fi

  # Environments.
  gh api "repos/$repo/environments/preview" >/dev/null 2>&1 && ok "environment: preview" ||
    bad "no preview environment"
  if json="$(gh api "repos/$repo/environments/production" 2>/dev/null)"; then
    have="$(gh api "repos/$repo/environments/production/deployment-branch-policies" \
      --jq '[.branch_policies[] | "\(.type):\(.name)"] | join(",")' || true)"
    [[ "$(jq -c .deployment_branch_policy <<<"$json")" == '{"protected_branches":false,"custom_branch_policies":true}' &&
      "$have" == "branch:main" ]] && ok "environment: production, from main only" ||
      bad "production isn't limited to main: $(jq -c .deployment_branch_policy <<<"$json") [$have]"
  else
    bad "no production environment"
  fi

  # The studio app sees the repo.
  json="$(studio_installation)"
  if [[ "$(jq -r .repository_selection <<<"$json")" == all ]] ||
    gh api "user/installations/$(jq -r .id <<<"$json")/repositories" --paginate \
      --jq ".repositories[].full_name" | grep -x "$repo" >/dev/null; then
    ok "studio app: has access"
  else
    bad "the studio app's installation doesn't include $repo"
  fi

  # Labels, as the template at the stamp's commit lists them.
  labels="$(gh label list -R "$repo" --limit 500 --json name,color,description || echo '[]')"
  # Outside the loop, so a commit missing from this clone stops the script.
  want_labels="$(labels_json "$commit" | jq -c '.[] | {name, color, description}')"
  while IFS= read -r want; do
    have="$(jq -c --argjson w "$want" '.[] | select(.name == $w.name) | {name, color, description}' <<<"$labels")"
    [[ "$have" == "$want" ]] && ok "label: $(jq -r .name <<<"$want")" ||
      bad "label $(jq -r .name <<<"$want"): want $want, have ${have:-nothing}"
  done <<<"$want_labels"

  gh label list -R "$studio_slug" --json name --jq '.[].name' --limit 500 | grep -x "$LOOSE_ENDS_LABEL" >/dev/null &&
    ok "label $LOOSE_ENDS_LABEL in $studio_slug" || bad "no $LOOSE_ENDS_LABEL label in $studio_slug"

  gh api "repos/$repo/vulnerability-alerts" >/dev/null 2>&1 && ok "Dependabot alerts: on" ||
    bad "Dependabot alerts: off"
  [[ "$(gh api "repos/$repo/automated-security-fixes" --jq .enabled 2>/dev/null)" == false ]] &&
    ok "Dependabot security updates: off" || bad "Dependabot security updates: not off"
}

# Every project: repos in the organisation whose default branch has the stamp.
projects() {
  local name
  for name in $(gh repo list "$ORG" --limit 500 --no-archived --json name --jq '.[].name'); do
    gh api "repos/$ORG/$name/contents/$STAMP" >/dev/null 2>&1 && echo "$name"
  done
  return 0
}

# ── Main ───────────────────────────────────────────────────────────────────

for tool in gh git jq; do command -v "$tool" >/dev/null || die "missing: $tool"; done

case "${1:-}" in
  --check)
    [[ -n "${2:-}" ]] || die "usage: $0 --check <name>"
    check_project "$ORG/$2"
    ;;
  --labels)
    shift
    commit="$(studio_main)"
    # shellcheck disable=SC2046 # repo names hold no spaces
    [[ $# -gt 0 ]] || set -- $(projects)
    [[ $# -gt 0 ]] || die "no projects in $ORG"
    for name in "$@"; do
      say "$ORG/$name"
      apply_labels "$ORG/$name" "$commit"
    done
    ;;
  "" | -*)
    sed -n '3,17p' "$0" | sed 's/^# \{0,1\}//'
    [[ "${1:-}" == --help ]]
    ;;
  *)
    repo="$ORG/$1"
    commit="$(studio_main)"
    say "Create"
    create_repo "$repo" "$commit"
    say "Apply"
    apply_settings "$repo"
    apply_ruleset "$repo"
    apply_environments "$repo"
    apply_app_access "$repo"
    apply_labels "$repo" "$commit"
    apply_studio_label
    apply_dependabot "$repo"
    say "Read back"
    check_project "$repo"
    ;;
esac

exit $wrong
