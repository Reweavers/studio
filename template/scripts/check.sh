#!/usr/bin/env bash
#
# The baseline checks. Studio-owned: a project adds its own checks elsewhere
# and never changes this file.
#
# Runs every baseline check in order, keeps going past a failure, prints one
# PASS, FAIL or EXEMPT line per gate, and exits non-zero if any gate failed.
#
# A per-file gate names the files it fails on, and passes when each of them is
# on its exception list, checks/exceptions/<gate>.txt. A gate the project has
# an exemption from, checks/exemptions/<gate>.md, is skipped. See
# checks/README.md.
#
# With CHECK_RESULTS_DIR set, it also writes there what the checks job's
# ratchet verdict reads: `checks`, one `<gate>\t<file|project>` line per gate,
# and `failing/<gate>`, the files each per-file gate that ran fails on.

set -uo pipefail

cd "$(dirname "$0")/.."

# The Worker gate names every test it runs, so its log shows each one passed.
# It gets an empty Alchemy home, so a saved login in ~/.alchemy can't be used:
# any resource that needs the real cloud fails the gate.
alchemy_home="$(mktemp -d)"
output="$(mktemp)"
trap 'rm -rf "$alchemy_home" "$output"' EXIT

# The Worker gate first fails on any test file under test/ but the Worker
# test: vitest.worker.config.ts runs only that one, since each test file
# deploys the stack and two would deploy the same stage at once. A project's
# own Worker tests go in test/worker.project.ts (ADR 0006). $strays is left
# unquoted so the files print on one line.
worker_no_stray_tests='strays="$(find test -name "*.test.ts" ! -path test/worker.test.ts | sort)"; if [[ -n "$strays" ]]; then echo "The Worker test is test/worker.test.ts alone, so these would not run:" $strays "- call their tests from test/worker.project.ts."; exit 1; fi'

# The lint gate's unix lines leave out each rule's help, such as where a
# restricted call should go, so on a failure it prints Oxlint's report
# again with them, to stderr, which the files parser doesn't read. Named
# `agent`, as the default turns into help-less `github` lines on Actions.
#
# name | files | command. `files` names the parser that reads, from the
# command's output, the files a per-file gate fails on; a whole-project gate
# has none. Warnings fail every gate that can emit them.
# The unit gate names its coverage reporters here, not in vitest.config.ts,
# which is the project's own file and no upgrade changes: the baseline checks
# read json-summary, automated review reads lcovonly's coverage/lcov.info for
# the lines a PR changes, and html and text are for people. On the command
# line they replace any list in the config.
checks=(
  "install||pnpm install --frozen-lockfile"
  "format|paths|pnpm exec oxfmt --list-different"
  "types|tsc|pnpm exec tsc --noEmit --pretty false"
  "lint|unix|pnpm exec oxlint --deny-warnings --format unix . || { status=\$?; pnpm exec oxlint --deny-warnings --format agent . >&2; exit \$status; }"
  "effect|unix|pnpm exec effect-tsgo patch --no-typescript --oxlint >&2 && pnpm exec oxlint --config .oxlintrc.effect.json --deny-warnings --format unix ."
  "unit||pnpm exec vitest run --coverage --coverage.reporter=text --coverage.reporter=json-summary --coverage.reporter=html --coverage.reporter=lcovonly"
  "worker||$worker_no_stray_tests; env -u CLOUDFLARE_API_TOKEN -u CLOUDFLARE_API_KEY -u CLOUDFLARE_EMAIL -u CLOUDFLARE_ACCOUNT_ID ALCHEMY_HOME='$alchemy_home' ALCHEMY_DEV=1 pnpm exec vitest run --config vitest.worker.config.ts --reporter=verbose"
)

# The files a per-file gate's output names, one per line, from the project
# root, sorted.
files_paths() { sed -n 's|^\./||; /^[^[:space:]]/p'; }
files_tsc() { sed -n 's|^\./||; s|^\(.*\)([0-9]*,[0-9]*): error .*|\1|p'; }
files_unix() { sed -n 's|^\./||; s|^\([^:]*\):[0-9]*:[0-9]*: .*|\1|p'; }

# The gate's exception list, without blank lines.
listed() { sed '/^[[:space:]]*$/d' "checks/exceptions/$1.txt" 2>/dev/null | sort -u; }

results="${CHECK_RESULTS_DIR:-}"
if [[ -n "$results" ]]; then
  rm -rf "$results"
  mkdir -p "$results/failing"
  : >"$results/checks"
fi

summary=()
failed=0

for gate in "${checks[@]}"; do
  name="${gate%%|*}"
  parser_and_command="${gate#*|}"
  parser="${parser_and_command%%|*}"
  command="${parser_and_command#*|}"
  kind=project
  [[ -n "$parser" ]] && kind="file"
  [[ -n "$results" ]] && printf '%s\t%s\n' "$name" "$kind" >>"$results/checks"
  echo
  if [[ -f "checks/exemptions/$name.md" ]]; then
    echo "── $name: exempt, see checks/exemptions/$name.md"
    summary+=("EXEMPT  $name")
    continue
  fi
  echo "── $name: $command"
  status=0
  bash -c "$command" | tee "$output" || status=$?

  if [[ -z "$parser" ]]; then
    if ((status == 0)); then
      summary+=("PASS  $name")
    else
      summary+=("FAIL  $name")
      failed=1
    fi
    continue
  fi

  failing="$("files_$parser" <"$output" | sort -u)"
  # One path per line, each ending in a newline, and nothing when none fail.
  failing_lines="${failing:+$failing$'\n'}"
  [[ -n "$results" ]] && printf '%s' "$failing_lines" >"$results/failing/$name"
  unlisted="$(comm -23 <(printf '%s' "$failing_lines") <(listed "$name"))"
  if ((status == 0)); then
    summary+=("PASS  $name")
  elif [[ -z "$failing" ]]; then
    echo "$name failed without naming a file."
    summary+=("FAIL  $name")
    failed=1
  elif [[ -n "$unlisted" ]]; then
    echo "$name fails on files its exception list doesn't name: $(tr '\n' ' ' <<<"$unlisted")"
    summary+=("FAIL  $name")
    failed=1
  else
    echo "$name fails only on files its exception list names: $(tr '\n' ' ' <<<"$failing")"
    summary+=("PASS  $name ($(wc -l <<<"$failing" | tr -d ' ') listed)")
  fi
done

echo
printf '%s\n' "${summary[@]}"
exit $failed
