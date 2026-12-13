#!/usr/bin/env bash
#
# Proves that scripts/upgrade-follow.sh brings a project's studio-owned files
# and stamp up to the template, and leaves everything else alone.
#
# Each case builds a small template and a project in scratch directories, as
# a studio commit and a project's main would hold them, runs the follow step
# and checks what it printed and what it left on disk. One case runs it on a
# copy of the real template/, so the list and the template can't drift apart
# unnoticed.
#
# Usage: scripts/upgrade-faults.sh [case ...]   (default: every case)

set -euo pipefail

studio_root="$(cd "$(dirname "$0")/.." && pwd)"
follow="$studio_root/scripts/upgrade-follow.sh"
work="$(mktemp -d "${TMPDIR:-/tmp}/upgrade-faults.XXXXXX")"
trap 'rm -rf "$work"' EXIT

STUDIO=Reweavers/studio
OLD=1111111111111111111111111111111111111111
NEW=2222222222222222222222222222222222222222

cases=(
  changed_file added_file removed_file
  up_to_date stamp_only_differs
  executable_bit project_files_untouched no_stamp_yet
  real_template worker_test_follows
)

# ── Helpers for building a case ────────────────────────────────────────────

# write PATH TEXT: a file with that text, under the current directory.
write() {
  mkdir -p "$(dirname "$1")"
  printf '%s\n' "$2" >"$1"
}

stamp_text() { printf '{\n  "studio": "%s",\n  "commit": "%s"\n}\n' "$STUDIO" "$1"; }

# A template with two callers and a check script, and a project created from
# it at $OLD, as the setup script leaves one. Each case then edits either.
fresh() {
  rm -rf "$work/template" "$work/project"
  mkdir -p "$work/template" "$work/project"
  cd "$work/template"
  write .github/workflows/pr.yml 'name: pr'
  write .github/workflows/main.yml 'name: main'
  write scripts/check.sh 'echo checks'
  chmod +x scripts/check.sh
  write tsconfig.json '{}'
  write src/worker.ts 'export const template = 1'
  write package.json '{"name": "template"}'
  cp -Rp . "$work/project"
  cd "$work/project"
  write package.json '{"name": "project"}'
  stamp_text "$OLD" >.github/studio-stamp.json
}

# ── Cases ──────────────────────────────────────────────────────────────────
# Each sets $expected, the lines the follow step must print, and may define
# check_after, which checks the project on disk afterwards.

case_changed_file() {
  write "$work/template/.github/workflows/pr.yml" 'name: pr, newer'
  expected='changed .github/workflows/pr.yml
changed .github/studio-stamp.json'
  check_after() {
    same .github/workflows/pr.yml
    stamp_is "$NEW"
  }
}

case_added_file() {
  write "$work/template/.github/workflows/issues.yml" 'name: issues'
  expected='added .github/workflows/issues.yml
changed .github/studio-stamp.json'
  check_after() {
    same .github/workflows/issues.yml
    stamp_is "$NEW"
  }
}

# The template dropped a caller: the project's copy goes too.
case_removed_file() {
  rm "$work/template/.github/workflows/main.yml"
  expected='removed .github/workflows/main.yml
changed .github/studio-stamp.json'
  check_after() {
    [[ ! -e .github/workflows/main.yml ]] || problem "main.yml is still there"
    stamp_is "$NEW"
  }
}

# Nothing to follow: no output, and the stamp keeps its commit.
case_up_to_date() {
  expected=''
  check_after() { stamp_is "$OLD"; }
}

# A newer studio commit whose studio-owned files are the same is no upgrade.
case_stamp_only_differs() {
  write "$work/template/src/worker.ts" 'export const template = 2'
  expected=''
  check_after() {
    stamp_is "$OLD"
    [[ "$(cat src/worker.ts)" == 'export const template = 1' ]] || problem "src/worker.ts followed the template"
  }
}

# git keeps the executable bit, so the follow step does too.
case_executable_bit() {
  chmod -x "$work/project/scripts/check.sh"
  expected='changed scripts/check.sh
changed .github/studio-stamp.json'
  check_after() { [[ -x scripts/check.sh ]] || problem "scripts/check.sh isn't executable"; }
}

# Only studio-owned files follow: the project's own files and a file the
# template has but doesn't own stay as they are.
case_project_files_untouched() {
  write "$work/template/.github/workflows/pr.yml" 'name: pr, newer'
  write "$work/template/vite.config.ts" 'export default {}'
  write "$work/project/src/game.ts" 'export const game = 1'
  write "$work/project/.github/workflows/own.yml" 'name: own'
  expected='changed .github/workflows/pr.yml
changed .github/studio-stamp.json'
  check_after() {
    [[ "$(cat package.json)" == '{"name": "project"}' ]] || problem "package.json changed"
    [[ -f src/game.ts && -f .github/workflows/own.yml ]] || problem "a project file went"
    [[ ! -e vite.config.ts ]] || problem "vite.config.ts, not studio-owned, was copied"
  }
}

# A project made before the stamp existed gets one.
case_no_stamp_yet() {
  rm "$work/project/.github/studio-stamp.json"
  write "$work/template/tsconfig.json" '{"strict": true}'
  expected='changed tsconfig.json
added .github/studio-stamp.json'
  check_after() { stamp_is "$NEW"; }
}

# The real template: a project behind on one caller follows only that one.
# Every studio-owned path the template holds must be the template's.
case_real_template() {
  rm -rf "$work/template" "$work/project"
  cp -Rp "$studio_root/template" "$work/template"
  rm -rf "$work/template/node_modules"
  cp -Rp "$work/template" "$work/project"
  cd "$work/project"
  stamp_text "$OLD" >.github/studio-stamp.json
  write .github/workflows/pr.yml 'name: pr, older'
  expected='changed .github/workflows/pr.yml
changed .github/studio-stamp.json'
  check_after() {
    same .github/workflows/pr.yml
    same scripts/check.sh
    [[ -x scripts/check.sh ]] || problem "scripts/check.sh isn't executable"
    stamp_is "$NEW"
  }
}

# The real template: a project whose Worker test predates the split, with its
# own tests in it, takes the studio's Worker test and config. Its own Worker
# tests, in test/worker.project.ts, stay as they are (ADR 0006).
case_worker_test_follows() {
  rm -rf "$work/template" "$work/project"
  cp -Rp "$studio_root/template" "$work/template"
  rm -rf "$work/template/node_modules"
  cp -Rp "$work/template" "$work/project"
  cd "$work/project"
  stamp_text "$OLD" >.github/studio-stamp.json
  write test/worker.test.ts "test('the project's own test')"
  write vitest.worker.config.ts 'export default {}'
  write test/worker.project.ts 'export default () => {}'
  expected='changed test/worker.test.ts
changed vitest.worker.config.ts
changed .github/studio-stamp.json'
  check_after() {
    same test/worker.test.ts
    same vitest.worker.config.ts
    [[ "$(cat test/worker.project.ts)" == 'export default () => {}' ]] || problem "test/worker.project.ts followed the template"
    stamp_is "$NEW"
  }
}

# ── Checks on the project afterwards ───────────────────────────────────────

problems=()
problem() { problems+=("$1"); }

# same PATH: the project's PATH is the template's, byte for byte.
same() { cmp -s "$work/template/$1" "$work/project/$1" || problem "$1 doesn't match the template"; }

# stamp_is COMMIT: the stamp names the studio and COMMIT, as setup writes it.
stamp_is() {
  [[ "$(cat "$work/project/.github/studio-stamp.json")" == "$(stamp_text "$1")" ]] ||
    problem "the stamp isn't at ${1:0:7}: $(cat "$work/project/.github/studio-stamp.json")"
}

# ── Run ────────────────────────────────────────────────────────────────────

if (($# > 0)); then cases=("$@"); fi

indent() { sed "s/^/       /"; }

wrong=0
for name in "${cases[@]}"; do
  fresh
  check_after() { :; }
  template="$work/template"
  "case_$name"
  problems=()
  status=0
  output="$(cd "$work/project" && bash "$follow" --template "$template" --studio "$STUDIO" --commit "$NEW" 2>&1)" || status=$?
  if ((status != 0)); then
    echo "WRONG  $name: the follow step broke (exit $status):"
    indent <<<"$output"
    wrong=1
    continue
  fi
  [[ "$output" == "$expected" ]] ||
    problem "it printed:
$(indent <<<"${output:-(nothing)}")
     not:
$(indent <<<"${expected:-(nothing)}")"
  check_after
  if ((${#problems[@]} == 0)); then
    echo "ok     $name"
  else
    echo "WRONG  $name:"
    printf '%s\n' "${problems[@]}" | indent
    wrong=1
  fi
done

exit $wrong
