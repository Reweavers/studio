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
# nothing. It pauses for the project's production Cloudflare token, made by
# hand, and on a re-run asks before replacing a stored one. A project is a repo
# in the organisation whose default branch holds the stamp file. ORG overrides
# the organisation (default: the studio repo's).
#
# Needs gh logged in as an organisation owner with the repo, workflow and
# admin:org scopes, plus git, jq and curl.

# `test && ok || bad` reads fine here: ok never fails.
# shellcheck disable=SC2015

set -euo pipefail

studio_root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$studio_root"

studio_slug="$(gh repo view --json nameWithOwner --jq .nameWithOwner)"
ORG="${ORG:-${studio_slug%%/*}}"

# The required checks, `<caller job> / <studio job>`: the `checks` and
# `preview` jobs of template/.github/workflows/pr.yml, and the `pnpm check`
# job of .github/workflows/checks.yml and `deploy and test` job of
# .github/workflows/preview.yml. Rename any and this must follow.
REQUIRED_CHECKS=('checks / pnpm check' 'preview / deploy and test')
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

# The required checks as a JSON array of strings.
required_checks_json() { printf '%s\n' "${REQUIRED_CHECKS[@]}" | jq -R . | jq -sc .; }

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
  # The Alchemy stack takes the project's name from here: it keys the stack's
  # state in an account's store, which every project deploying there shares.
  jq --arg name "${repo#*/}" '.name = $name' "$work/package.json" >"$work/package.json.new"
  mv "$work/package.json.new" "$work/package.json"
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
  body="$(jq -n --arg name "$RULESET" --argjson checks "$(required_checks_json)" \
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
          required_status_checks: [$checks[] | {context: ., integration_id: $app}]}}
      ]}')"
  id="$(gh api "repos/$repo/rulesets" --jq ".[] | select(.name == \"$RULESET\") | .id")"
  if [[ -n "$id" ]]; then
    gh api -X PUT "repos/$repo/rulesets/$id" --input - <<<"$body" >/dev/null
  else
    gh api -X POST "repos/$repo/rulesets" --input - <<<"$body" >/dev/null
  fi
  echo "Ruleset $RULESET: PRs only, $(required_checks_json) required, no bypass."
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

has_production_token() {
  gh secret list -R "$1" --env production --json name --jq '.[].name' 2>/dev/null |
    grep -x CLOUDFLARE_API_TOKEN >/dev/null
}

is_account_id() { [[ "$1" =~ ^[0-9a-f]{32}$ ]]; }

# The preview account's ID, from the organisation variable wiring step 1
# stored. A production ID must differ from it: both are 32 hex characters, so
# only this tells a pasted preview ID apart.
preview_account_id() {
  gh variable get CLOUDFLARE_PREVIEW_ACCOUNT_ID --org "$ORG" 2>/dev/null || true
}

# Prints why $1 can't be the production account's ID, or nothing when it can.
production_account_id_problem() {
  local id="$1" preview="$2"
  if ! is_account_id "$id"; then
    echo "not 32 hex characters"
  elif [[ "$id" == "$preview" ]]; then
    echo "it's the preview account's ID (CLOUDFLARE_PREVIEW_ACCOUNT_ID)"
  fi
}

# The production token: made by hand in the production account's dashboard,
# trimmed to what the app uses, and stored in the repo's `production`
# environment as CLOUDFLARE_API_TOKEN, beside the account's ID as the variable
# CLOUDFLARE_ACCOUNT_ID. main.yml's deploy job takes both from there. The
# scratch project has its own, like every project.
apply_production_token() {
  local repo="$1" account="" preview problem token verify reply
  if has_production_token "$repo"; then
    if [[ ! -t 0 ]]; then
      echo "Production token: stored already, kept."
      return
    fi
    read -r -p "A production token is stored already. Replace it? [y/N] " reply
    if [[ ! "$reply" =~ ^[Yy] ]]; then
      echo "Production token: kept."
      return
    fi
  elif [[ ! -t 0 ]]; then
    echo "Production token: none stored, and no terminal to ask for one. Re-run from a terminal."
    return
  fi

  preview="$(preview_account_id)"
  is_account_id "$preview" ||
    die "can't read the organisation variable CLOUDFLARE_PREVIEW_ACCOUNT_ID, which a production ID must differ from"
  account="$(gh variable get CLOUDFLARE_ACCOUNT_ID -R "$repo" --env production 2>/dev/null || true)"
  problem="$(production_account_id_problem "$account" "$preview")"
  if [[ -n "$account" && -n "$problem" ]]; then
    echo "The stored production account ID won't do: $problem."
  fi
  while [[ -n "$problem" ]]; do
    read -r -p "The Cloudflare production account's ID (32 hex characters; in its dashboard, Cmd/Ctrl+K, 'Copy account ID'): " account
    problem="$(production_account_id_problem "$account" "$preview")"
    [[ -z "$problem" ]] || echo "That won't do: $problem."
  done

  cat <<TEXT

Make $repo's production token by hand, in the production account:
  https://dash.cloudflare.com/$account/api-tokens
  Account API tokens → Create Token → Custom token, named '${repo#*/}-production'.
  Give it only what the app uses, each on this account. The template's app uses
  Workers Scripts: Edit, Workers KV Storage: Edit, Account Settings: Read, and
  Secrets Store: Edit, where the Alchemy state store keeps its keys. Edit
  includes Read, so add no Read beside it. If the app has a D1 database (D1 is
  Cloudflare's SQL database), also add D1: Edit. A Durable Object needs nothing
  beyond Workers Scripts. If a deploy fails for want of a permission, add it
  and note which.
TEXT
  read -r -s -p "Paste the token (hidden), then press Enter: " token
  echo
  [[ -n "$token" ]] || die "no token given"
  verify="$(curl -sS -H "Authorization: Bearer $token" \
    "https://api.cloudflare.com/client/v4/accounts/$account/tokens/verify" |
    jq -r '.result.status // "unknown"' 2>/dev/null || echo unknown)"
  [[ "$verify" == active ]] || die "Cloudflare doesn't say the token is active on account $account (got: $verify)"
  gh secret set CLOUDFLARE_API_TOKEN -R "$repo" --env production --body "$token"
  unset token
  gh variable set CLOUDFLARE_ACCOUNT_ID -R "$repo" --env production --body "$account"
  echo "Production token: stored in $repo's production environment, for account $account."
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
  local repo="$1" json stamp commit labels want want_labels have rules ruleset problem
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

  # Ruleset: active on the default branch, PRs only, exactly the required
  # checks from GitHub Actions, nobody bypasses.
  ruleset="$(gh api "repos/$repo/rulesets" --jq ".[] | select(.name == \"$RULESET\") | .id" || true)"
  if [[ -z "$ruleset" ]]; then
    bad "no ruleset $RULESET"
  else
    rules="$(gh api "repos/$repo/rulesets/$ruleset" || echo '{}')"
    jq -e --argjson checks "$(required_checks_json)" --argjson app "$GITHUB_ACTIONS_APP_ID" '
      .enforcement == "active"
      and .conditions.ref_name.include == ["~DEFAULT_BRANCH"]
      and (.bypass_actors | length) == 0
      and ([.rules[].type] | contains(["deletion", "non_fast_forward", "pull_request", "required_status_checks"]))
      and ([.rules[] | select(.type == "required_status_checks") | .parameters.required_status_checks[]]
           | sort_by(.context)) == ([$checks[] | {context: ., integration_id: $app}] | sort_by(.context))' \
      <<<"$rules" >/dev/null &&
      ok "ruleset: PRs only, requires $(required_checks_json), no bypass" ||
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
  has_production_token "$repo" && ok "production token: stored" ||
    bad "no CLOUDFLARE_API_TOKEN secret in the production environment"
  have="$(gh variable get CLOUDFLARE_ACCOUNT_ID -R "$repo" --env production 2>/dev/null || true)"
  if [[ -z "$have" ]]; then
    bad "no CLOUDFLARE_ACCOUNT_ID variable in the production environment"
  else
    problem="$(production_account_id_problem "$have" "$(preview_account_id)")"
    [[ -z "$problem" ]] && ok "production account: CLOUDFLARE_ACCOUNT_ID set, not the preview account's" ||
      bad "production CLOUDFLARE_ACCOUNT_ID won't do: $problem"
  fi

  # The project's name in package.json, which names its Alchemy stack.
  have="$(gh api -H 'Accept: application/vnd.github.raw' "repos/$repo/contents/package.json" 2>/dev/null |
    jq -r .name 2>/dev/null || true)"
  [[ "$have" == "${repo#*/}" ]] && ok "package.json name: $have, which names the Alchemy stack" ||
    bad "package.json name is '${have:-nothing}', not '${repo#*/}': it names the Alchemy stack"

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

for tool in gh git jq curl; do command -v "$tool" >/dev/null || die "missing: $tool"; done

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
    sed -n '3,19p' "$0" | sed 's/^# \{0,1\}//'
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
    apply_production_token "$repo"
    apply_app_access "$repo"
    apply_labels "$repo" "$commit"
    apply_studio_label
    apply_dependabot "$repo"
    say "Read back"
    check_project "$repo"
    ;;
esac

exit $wrong
