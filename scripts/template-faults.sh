#!/usr/bin/env bash
#
# Proves that `pnpm check` in template/ catches what each gate is for.
#
# Copies template/ to a scratch directory, runs `pnpm check` on the clean copy
# (which must pass), then makes deliberate faulty changes, at least one per
# gate, and checks that `pnpm check` exits non-zero with that gate, and only
# that gate, marked FAIL in its summary. A fault named `<gate>_<what>` is a
# further fault for that gate. A fault with an `expected_gates_<fault>` names
# the gates it fails instead, and none means `pnpm check` must pass: those
# prove a gate spares what an exception list or exemption excuses. A fault
# with an `expected_files_<fault>` names files the run must leave non-empty,
# as the clean run must leave the unit gate's coverage files.
#
# Usage: scripts/template-faults.sh [fault ...]   (default: every fault)

set -euo pipefail

studio_root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/template-faults.XXXXXX")"
trap 'rm -rf "$work"' EXIT

faults=(install format types lint lint_correctness lint_effect_promise effect unit worker worker_remote
  worker_stray_test worker_no_project_tests
  format_listed types_listed lint_listed lint_listed_other effect_listed unit_exempt
  unit_own_reporters)

rsync -a --exclude node_modules --exclude .alchemy --exclude coverage \
  "$studio_root/template/" "$work/"
cd "$work"
git init -q
git add -A
git -c user.name=faults -c user.email=faults@localhost commit -qm clean
pnpm install --frozen-lockfile >/dev/null

# Each fault is one small edit that only its own gate should notice.
fault_install() {
  # package.json asks for a version the lockfile doesn't hold.
  sed -i.bak 's/"vite": "[^"]*"/"vite": "8.3.7"/' package.json
}
fault_format() {
  # Double quotes where the formatter wants single ones.
  sed -i.bak "s/from 'effect'/from \"effect\"/" src/main.ts
}
fault_types() {
  # A type error in the Alchemy stack, which tsc must cover.
  printf "\nexport const notANumber: number = 'x'\n" >>alchemy.run.ts
}
fault_lint() {
  # A type assertion, which the scaffold's Oxlint settings forbid.
  printf "\nexport const asserted = 1 as number\n" >>src/worker.ts
}
fault_lint_correctness() {
  # A debugger statement, which Oxlint's correctness category forbids. Fails
  # if that category is switched off again in .oxlintrc.json.
  printf "\nexport function pause(): void {\n  debugger\n}\n" >>src/worker.ts
}
fault_lint_effect_promise() {
  # A fetch in Effect.promise, which turns its rejection into a defect: the
  # Effect.tryPromise standard, enforced by no-restricted-properties.
  printf "\nexport const page = Effect.promise(() => fetch('https://example.com'))\n" >>src/worker.ts
}
fault_effect() {
  # A floating Effect: built and never run. The generator yields once, so
  # Oxlint's require-yield leaves it to the effect gate.
  cat >>alchemy.run.ts <<'EOF'

export const lost = Effect.gen(function* () {
  yield* Effect.void
  Effect.log('never logged')
})
EOF
}
fault_unit() {
  # The counter adds two.
  sed -i.bak 's/count => count + 1/count => count + 2/' src/Counter.ts
}
fault_worker() {
  # The Worker's visit counter adds two.
  sed -i.bak 's/const next = visits + 1/const next = visits + 2/' src/worker.ts
}
fault_worker_remote() {
  # The KV namespace uses the real cloud even in dev, which needs credentials
  # the Worker gate must not have, even with a login saved in ~/.alchemy.
  perl -0pi -e 's/\.pipe\(retainInProduction\)/.pipe(\n  Alchemy.remote(),\n  retainInProduction,\n)/' \
    alchemy.run.ts
}
fault_worker_stray_test() {
  # A second Worker test file, which would deploy the same stage at once as
  # test/worker.test.ts. A project's Worker tests go in test/worker.project.ts.
  cat >test/extra.test.ts <<'EOF'
import { expect, test } from 'vitest'

test('runs', () => {
  expect(1).toBe(1)
})
EOF
}
fault_worker_no_project_tests() {
  # The project's own Worker tests are gone: the Worker test can't run them.
  rm test/worker.project.ts
}
# A per-file gate passes when every file it fails on is listed, and fails
# when one isn't. Each lists the file its gate's fault breaks.
list() { printf '%s\n' "$2" >>"checks/exceptions/$1.txt"; }
fault_format_listed() { fault_format; list format src/main.ts; }
fault_types_listed() { fault_types; list types alchemy.run.ts; }
fault_lint_listed() { fault_lint; list lint src/worker.ts; }
fault_lint_listed_other() { fault_lint; list lint src/main.ts; }
fault_effect_listed() { fault_effect; list effect alchemy.run.ts; }
fault_unit_exempt() {
  # An exemption skips its gate.
  fault_unit
  mkdir -p checks/exemptions
  printf 'This project has no unit tests.\n' >checks/exemptions/unit.md
}
fault_unit_own_reporters() {
  # A project's own coverage reporters in vitest.config.ts, which the unit
  # gate's command-line reporters must replace.
  sed -i.bak "s|^\( *\)// The reporters are set by.*|\1reporter: ['text'],|" vitest.config.ts
}
expected_gates_format_listed=
expected_gates_types_listed=
expected_gates_lint_listed=
expected_gates_effect_listed=
expected_gates_unit_exempt=
expected_text_unit_exempt='EXEMPT  unit'
expected_gates_unit_own_reporters=

# The import of test/worker.project.ts breaks the types gate as well.
expected_gates_worker_no_project_tests='types worker'
expected_text_worker_stray_test='test/extra.test.ts'

# The files the baseline checks and automated review read from the unit gate.
coverage_files='coverage/coverage-summary.json coverage/lcov.info'
expected_files_clean="$coverage_files"
expected_files_unit_own_reporters="$coverage_files"

# Text the log must contain, for faults whose gate could fail for other reasons.
# Alchemy names the resource that needs the cloud, with CI set or not.
# The rule's help, which only Oxlint's full report prints, says where it goes.
expected_text_lint_effect_promise='goes in Effect.tryPromise'
expected_text_worker_remote='These resources require Cloudflare credentials'

reset() {
  git checkout -q -- .
  git clean -qfd
  rm -rf coverage
}

# Checks that each of the files named is there and not empty.
expect_files() {
  local label="$1" file missing=""
  for file in $2; do
    [[ -s "$file" ]] || missing+=" $file"
  done
  [[ -z "$missing" ]] && return 0
  echo "WRONG $label: the run left no${missing}"
  return 1
}

# Runs `pnpm check`, then checks its exit code, that the FAIL lines in its
# summary are exactly the expected gate (or none), and that its output holds
# the expected text, if any.
expect_check() {
  local label="$1" expected="$2" text="${3:-}" log="$work/.check-$1.log" status=0
  pnpm check >"$log" 2>&1 || status=$?
  local failed
  failed="$(sed -n 's/^FAIL  //p' "$log" | tr '\n' ' ' | sed 's/ $//')"
  if [[ -n "$text" ]] && ! grep -q "$text" "$log"; then
    echo "WRONG $label: the output doesn't contain '$text'"
  elif [[ -z "$expected" && $status -eq 0 && -z "$failed" ]] ||
    [[ -n "$expected" && $status -ne 0 && "$failed" == "$expected" ]]; then
    echo "ok    $label"
    return 0
  fi
  echo "WRONG $label: exit $status, failed gates: [${failed}], expected: [${expected}]"
  sed 's/^/      /' "$log" | tail -40
  return 1
}

selected=("$@")
[[ ${#selected[@]} -eq 0 ]] && selected=("${faults[@]}")

result=0
reset
expect_check clean "" || result=1
expect_files clean "$expected_files_clean" || result=1
for fault in "${selected[@]}"; do
  reset
  "fault_$fault"
  # A new file counts as a change, so untracked files are compared too.
  if [[ -z "$(git status --porcelain)" ]]; then
    echo "WRONG $fault: the fault changed nothing"
    result=1
    continue
  fi
  text_var="expected_text_$fault"
  gates_var="expected_gates_$fault"
  expected="${fault%%_*}"
  declare -p "$gates_var" &>/dev/null && expected="${!gates_var}"
  expect_check "$fault" "$expected" "${!text_var:-}" || result=1
  files_var="expected_files_$fault"
  expect_files "$fault" "${!files_var:-}" || result=1
done
reset

exit $result
