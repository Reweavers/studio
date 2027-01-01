#!/usr/bin/env bash
#
# Three mechanical checks on the studio's own files.
#
# 1. A sparse checkout carries what its scripts need. A workflow that checks
#    out studio scripts with `sparse-checkout: |` gets only the paths it
#    lists, so a listed script that sources a helper, or reads a file from
#    beside itself (studio-owned.txt), fails only in CI unless that file is
#    listed too. Every listed path must also exist.
# 2. The task files point at the studio-owned list instead of copying it: no
#    tasks/*/task.md names a path from scripts/studio-owned.txt. Naming
#    studio-owned.txt itself is how they point at it. A path under
#    `template/` is the template's own copy, which a studio task such as
#    sharpen reads on purpose, so it doesn't count.
# 3. The template's Node and pnpm versions agree: template/mise.toml, which
#    installs them, pins exactly what package.json's `engines` and
#    `packageManager` ask for, and .node-version while it is there.
#
# The workflows are read with awk, not yq: yq is on the runners but not on a
# Mac by default, and the blocks are all one shape. A `sparse-checkout:` in
# any other shape than a `|` block fails the check, so none is skipped.
#
# Usage: scripts/studio-lint.sh [studio-root]   (default: this script's repo)

set -euo pipefail

root="${1:-$(cd "$(dirname "$0")/.." && pwd)}"
cd "$root"

problems=()

# ── 1. Sparse checkouts ────────────────────────────────────────────────────

# Each workflow's sparse-checkout lists as "LINE<TAB>PATH" lines, one block
# after another with a "LINE<TAB>" line opening each; "LINE<TAB>!shape" for
# a sparse-checkout this can't read.
sparse_blocks() {
  awk '
    function indent(s) { match(s, /^ */); return RLENGTH }
    inblock {
      if ($0 ~ /^[ \t]*$/) next
      if (indent($0) <= key) { inblock = 0 }
      else {
        p = $0; sub(/^ +/, "", p); sub(/[ \t]+#.*$/, "", p); sub(/[ \t]+$/, "", p)
        if (p !~ /^#/) print NR "\t" p
        next
      }
    }
    /^[ \t]*sparse-checkout:/ {
      if ($0 ~ /sparse-checkout:[ \t]*\|[ \t]*(#.*)?$/) { key = indent($0); inblock = 1; print NR "\t" }
      else print NR "\t!shape"
    }
  ' "$1"
}

# The files a script reads from its own directory, as paths from that
# directory: `$(dirname "${BASH_SOURCE[0]}")/X` and `$(dirname "$0")/X`, and
# `$var/X` where var="$(cd "$(dirname "$0")" && pwd)". Paths that climb out
# with .. name the repo, not a neighbour, and are left out.
beside_files() {
  local script="$1" vars var
  # shellcheck disable=SC2016 # literal $ in the patterns
  {
    grep -oE 'dirname "(\$\{BASH_SOURCE\[0\]\}|\$0)"\)"?/[A-Za-z0-9_./-]+' "$script" || true
    vars="$({ grep -oE '^[ \t]*[A-Za-z_][A-Za-z0-9_]*="\$\(cd "\$\(dirname "(\$\{BASH_SOURCE\[0\]\}|\$0)"\)" && pwd\)"' "$script" || true; } |
      sed -E 's/^[ \t]*([A-Za-z_][A-Za-z0-9_]*)=.*/\1/')"
    for var in $vars; do
      grep -oE "\\\$(\\{$var\\}|$var)/[A-Za-z0-9_./-]+" "$script" || true
    done
  } | sed -E 's|^[^/]*/||' | grep -v '\.\.' | sort -u || true
}

# Whether a sparse list (one path per line) carries a path: the path itself,
# or a directory above it, or a pattern matching it.
carries() {
  local list="$1" path="$2" entry
  while IFS= read -r entry; do
    entry="${entry#/}"
    entry="${entry%/}"
    [[ -z "$entry" || "$entry" == '!'* ]] && continue
    # shellcheck disable=SC2053 # the entry is a pattern on purpose
    if [[ "$path" == "$entry" || "$path" == "$entry/"* || "$path" == $entry ]]; then
      return 0
    fi
  done <<<"$list"
  return 1
}

# The checked-out scripts a sparse list holds: listed .sh files, and the .sh
# files under a listed directory.
listed_scripts() {
  local entry
  while IFS= read -r entry; do
    entry="${entry#/}"
    entry="${entry%/}"
    if [[ -d "$entry" ]]; then
      find "$entry" -name '*.sh' -type f
    elif [[ "$entry" == *.sh && -f "$entry" ]]; then
      echo "$entry"
    fi
  done <<<"$1"
}

check_block() {
  local workflow="$1" line="$2" list="$3" entry script dep queue seen
  while IFS= read -r entry; do
    [[ -z "$entry" || "$entry" == '!'* ]] && continue
    case "$entry" in *'*'* | *'?'* | *'['*) continue ;; esac
    if [[ ! -e "${entry#/}" ]]; then
      problems+=("$workflow:$line: sparse-checkout lists $entry, which does not exist")
    fi
  done <<<"$list"
  # A helper's own helpers count too, so walk until nothing new turns up.
  queue="$(listed_scripts "$list")"
  seen=""
  while [[ -n "$queue" ]]; do
    script="${queue%%$'\n'*}"
    if [[ "$queue" == *$'\n'* ]]; then queue="${queue#*$'\n'}"; else queue=""; fi
    case $'\n'"$seen"$'\n' in *$'\n'"$script"$'\n'*) continue ;; esac
    seen+="$script"$'\n'
    [[ -f "$script" ]] || continue
    while IFS= read -r dep; do
      [[ -z "$dep" ]] && continue
      dep="$(dirname "$script")/$dep"
      if ! carries "$list" "$dep"; then
        problems+=("$workflow:$line: sparse-checkout lists $script, which needs $dep; list it too")
      fi
      [[ "$dep" == *.sh ]] && queue+="${queue:+$'\n'}$dep"
    done < <(beside_files "$script")
  done
}

for workflow in .github/workflows/*.yml template/.github/workflows/*.yml; do
  [[ -f "$workflow" ]] || continue
  line="" list=""
  while IFS=$'\t' read -r n path; do
    if [[ "$path" == '!shape' ]]; then
      problems+=("$workflow:$n: sparse-checkout is not a '|' block, which this check can't read")
    elif [[ -z "$path" ]]; then
      [[ -n "$line" ]] && check_block "$workflow" "$line" "$list"
      line="$n" list=""
    else
      list+="$path"$'\n'
    fi
  done < <(sparse_blocks "$workflow")
  [[ -n "$line" ]] && check_block "$workflow" "$line" "$list"
done

# ── 2. Task files and the studio-owned list ────────────────────────────────

owned="$(grep -vE '^[ \t]*(#|$)' scripts/studio-owned.txt | sort -u)"
for task in tasks/*/task.md; do
  [[ -f "$task" ]] || continue
  while IFS= read -r path; do
    [[ -z "$path" ]] && continue
    pattern="$(printf '%s' "$path" | sed 's/[][\.*^$+?(){}|]/\\&/g')"
    # The path as a whole word: after a space, backtick, slash (.studio/X)
    # or the line's start, and not running on into a longer name. The
    # template's copy, template/X, is taken out of each line first.
    hits="$(sed -E "s#template/$pattern##g" "$task" |
      grep -nE "(^|[^A-Za-z0-9_.-])$pattern([^A-Za-z0-9_./-]|\\.([^A-Za-z0-9_]|\$)|\$)" | cut -d: -f1 | paste -sd, - || true)"
    if [[ -n "$hits" ]]; then
      problems+=("$task:$hits: names $path, a studio-owned file; point at .studio/scripts/studio-owned.txt instead")
    fi
  done <<<"$owned"
done

# ── 3. The template's tool versions ────────────────────────────────────────

# mise_pin TOOL: the version template/mise.toml pins, or nothing.
mise_pin() { sed -n "s/^$1 = \"\([^\"]*\)\".*/\1/p" template/mise.toml; }

# agrees TOOL PLACE VERSION: a problem unless PLACE's version is mise's pin.
agrees() {
  local pin
  pin="$(mise_pin "$1")"
  [[ "$3" == "$pin" ]] ||
    problems+=("template/mise.toml: pins $1 at '$pin', but $2 says '$3'")
}

for tool in node pnpm; do
  [[ "$(mise_pin "$tool")" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
    problems+=("template/mise.toml: has no exact '$tool = \"1.2.3\"' line")
  agrees "$tool" "package.json's engines" "$(jq -r --arg tool "$tool" '.engines[$tool] // ""' template/package.json)"
done
agrees pnpm "package.json's packageManager" "$(jq -r '.packageManager // "" | sub("^pnpm@"; "")' template/package.json)"
if [[ -f template/.node-version ]]; then
  agrees node .node-version "$(<template/.node-version)"
fi

if ((${#problems[@]} > 0)); then
  printf '%s\n' "${problems[@]}" >&2
  exit 1
fi
echo "studio-lint: sparse checkouts carry their scripts' files, no task copies the studio-owned list, and the template's tool versions agree"
