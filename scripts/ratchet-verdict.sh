#!/usr/bin/env bash
#
# The verdict on a project PR: does it keep the studio-owned files unchanged,
# and does it keep the ratchet rules? Model-free. The checks job runs it after
# `pnpm check`, from the studio repo, so a PR can't change what it enforces.
#
# Usage, from the project's root:
#   ratchet-verdict.sh --base REV --head REV --results DIR \
#     --author LOGIN --branch NAME --human LOGIN --app LOGIN
#
#   --base, --head  the PR's base and head commits. In the checks job these are
#                   the merge commit's first parent and the merge commit.
#   --results       what `pnpm check` wrote for the head, with
#                   CHECK_RESULTS_DIR set: `checks`, one `<check>\t<file|project>`
#                   line per baseline check, and `failing/<check>`, the files
#                   each per-file check that ran fails, one per line.
#   --author        the PR's author, and --branch its head branch.
#   --human, --app  the human's login and the studio app's (`<slug>[bot]`).
#
# Prints one line per broken rule and exits 1 if any broke, 0 if none.
#
# Exception lists and exemptions (ADR 0004):
#   checks/exceptions/<check>.txt  the files <check> is not yet enforced on,
#                                  one path from the project root per line
#   checks/exemptions/<check>.md   the project's opt-out of <check>, its
#                                  content the written reason

set -euo pipefail

# The files a project never changes: the caller workflows, the baseline check
# configs and the stamp. Only the studio app changes them, in an upgrade or
# adoption PR. Add a template file here when it becomes one of these.
STUDIO_OWNED=(
  .github/workflows/pr.yml
  .github/workflows/comment.yml
  .github/workflows/main.yml
  .github/workflows/issues.yml
  .github/workflows/review.yml
  scripts/check.sh
  .oxfmtrc.json
  .oxlintrc.json
  .oxlintrc.effect.json
  tsconfig.json
  .github/studio-stamp.json
)

die() {
  printf 'error: %s\n' "$1" >&2
  exit 2
}

base='' head='' results='' author='' branch='' human='' app=''
while (($# > 0)); do
  (($# >= 2)) || die "$1 needs a value"
  case "$1" in
    --base) base="$2" ;;
    --head) head="$2" ;;
    --results) results="$2" ;;
    --author) author="$2" ;;
    --branch) branch="$2" ;;
    --human) human="$2" ;;
    --app) app="$2" ;;
    *) die "unknown argument: $1" ;;
  esac
  shift 2
done
[[ -n "$base" && -n "$head" ]] || die "--base and --head are required"
[[ -n "$author" ]] || die "--author is required: is this a pull_request run?"
# Every path here is from the repo's root, which must be the project's.
[[ -z "$(git rev-parse --show-prefix)" ]] || die "run it from the repo's root"

broken=0
fail() {
  printf 'FAIL  %s\n' "$1"
  broken=1
}

# ── Who opened the PR ──────────────────────────────────────────────────────

# An adoption or upgrade PR: opened by the studio app on its branch.
is_adoption_or_upgrade_pr() {
  [[ -n "$app" && "$author" == "$app" ]] &&
    [[ "$branch" == studio/adopt-* || "$branch" == studio/upgrade ]]
}

# ── Studio-owned files ─────────────────────────────────────────────────────

# What the PR changes: a status, then one path, or two for a rename or copy.
diff="$(git diff --name-status -M "$base" "$head")"

# Every path the PR touches: both sides of a rename, deletions included.
touched="$(cut -f2- <<<"$diff" | tr '\t' '\n' | sort -u)"

if ! is_adoption_or_upgrade_pr; then
  for path in "${STUDIO_OWNED[@]}"; do
    if grep -qxF "$path" <<<"$touched"; then
      fail "$path: studio-owned, so only an upgrade or adoption PR from the studio app changes it. Change it in the studio repo's template/."
    fi
  done
fi

# ── The ratchet rules ──────────────────────────────────────────────────────

[[ -f "$results/checks" ]] || die "no $results/checks: run pnpm check with CHECK_RESULTS_DIR=$results first"

# The files the PR adds or changes, as the head names them: a rename is a
# change to its new path.
changed="$(awk -F'\t' '$1 !~ /^D/ { print $NF }' <<<"$diff" | sort -u)"

# The files the PR changes, as the base names them: a rename is a change to
# its old path.
changed_from="$(awk -F'\t' '$1 ~ /^[MTR]/ { print $2 }' <<<"$diff" | sort -u)"

# list_at REV CHECK: CHECK's exception list at REV, one path per line.
list_at() { { git show "$1:checks/exceptions/$2.txt" 2>/dev/null || true; } | sed '/^[[:space:]]*$/d' | sort -u; }

# per_file_checks: the checks that judge files one by one.
per_file_checks() { awk -F'\t' '$2 == "file" { print $1 }' "$results/checks"; }

# exempt REV CHECK: the project is exempt from CHECK at REV.
exempt() { git cat-file -e "$1:checks/exemptions/$2.md" 2>/dev/null; }

for check in $(per_file_checks); do
  exempt "$head" "$check" && continue
  failing="$results/failing/$check"
  if [[ ! -f "$failing" ]]; then
    fail "$check: no results, so its rules can't be judged: did pnpm check stop early?"
    continue
  fi

  # Rule 1: a new or changed file must pass every check, even if listed.
  while IFS= read -r path; do
    [[ -n "$path" ]] || continue
    if grep -qxF "$path" "$failing"; then
      fail "$path: new or changed, so it must pass $check, listed or not"
    fi
  done <<<"$changed"

  # Rule 2: a PR that changes a listed file must make it pass and remove it
  # from the list.
  head_list="$(list_at "$head" "$check")"
  while IFS= read -r path; do
    [[ -n "$path" ]] || continue
    if grep -qxF "$path" <<<"$changed_from" && grep -qxF "$path" <<<"$head_list"; then
      fail "$path: changed, so take it off $check's exception list"
    fi
  done < <(list_at "$base" "$check")

  # Rule 3: a listed file that already passes is a stale listing. A file rule
  # 2 has just named is left to it.
  while IFS= read -r path; do
    [[ -n "$path" ]] || continue
    grep -qxF "$path" "$failing" && continue
    grep -qxF "$path" <<<"$changed_from" && continue
    fail "$path: passes $check, so its listing is stale: take it off $check's exception list"
  done <<<"$head_list"
done

# files_in REV DIR SUFFIX: the names, less SUFFIX, of DIR's files at REV.
files_in() {
  git ls-tree --name-only "$1" "$2/" | sed -n "s|^$2/\(.*\)$3\$|\1|p"
}

# Rule 4: removing entries is always allowed. Adding one, to an exception
# list or as an exemption, needs the human, or an adoption or upgrade PR.
may_add() { [[ -n "$human" && "$author" == "$human" ]] || is_adoption_or_upgrade_pr; }
who="the human, or the studio app on an adoption or upgrade branch"

# all_checks: every baseline check, per-file or whole-project.
all_checks() { cut -f1 "$results/checks"; }

for check in $(files_in "$head" checks/exceptions '\.txt'); do
  if ! per_file_checks | grep -qxF "$check"; then
    fail "checks/exceptions/$check.txt: $check isn't a per-file check, so it has no exception list"
  fi
  while IFS= read -r path; do
    [[ -n "$path" ]] || continue
    may_add || fail "$path: added to $check's exception list, which only $who may do"
  done < <(comm -13 <(list_at "$base" "$check") <(list_at "$head" "$check"))
done

for check in $(files_in "$head" checks/exemptions '\.md'); do
  file="checks/exemptions/$check.md"
  if ! all_checks | grep -qxF "$check"; then
    fail "$file: $check isn't a baseline check, so there is nothing to be exempt from"
  fi
  if ! exempt "$base" "$check"; then
    may_add || fail "$file: an exemption from $check added, which only $who may do"
  fi
  if [[ ! "$(git show "$head:$file")" =~ [^[:space:]] ]]; then
    fail "$file: an exemption needs its written reason as the file's content"
  fi
done

if ((broken == 0)); then
  echo "PASS  studio-owned files unchanged, ratchet rules kept"
fi
exit $broken
