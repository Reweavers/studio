#!/usr/bin/env bash
#
# The posting step's report: turns the findings file an automated review's
# harness step wrote into the review report, and decides the conclusion of
# the `automated review` check run: failure if any finding is blocking.
# Model-free, and it posts nothing: the workflow posts what it writes.
#
# The findings file is JSON, in the shape tasks/review/findings.schema.json
# gives the harness:
#
#   { "summary": "…",
#     "findings": [ { "severity": "blocking" | "suggestion" | "lesson",
#                     "title": "…", "why": "…",
#                     "path": "src/x.ts" | null, "line": 12 | null,
#                     "standard": "no-type-assertions.md" | null,
#                     "upstream": "https://…" | null } ],
#     "earlier": [ { "title": "…", "status": "fixed" | "stands" } ] }
#
# `earlier` holds the findings of the PR's last review report, each fixed or
# still standing; each review covers the whole PR, so one that stands is
# also among `findings`.
#
# Each finding links the standard it names, at the studio commit review read
# (--standards-url), if that file is in --standards; or else its upstream
# doc; or else it says "No standard yet". A standard that isn't there, or an
# upstream that isn't a plain https URL, counts as neither, and the report
# says so. The model's text can't mention anyone or carry HTML, so it can't
# forge the studio's hidden markers.
#
# Usage:
#   scripts/review-report.sh (--findings FILE | --too-large LINES --limit N) \
#     --standards DIR --standards-url URL --code-url URL --report OUT
#
# --code-url is the blob URL of the reviewed commit, without a trailing
# slash. With --too-large LINES --limit N in place of --findings, the report
# is only the note that the diff's LINES changed lines are over N, the limit
# scripts/review-gate.sh printed, and too many to review well, under the
# hidden marker `<!-- studio:too-large -->`, and the conclusion is neutral:
# nothing was reviewed. It writes the report to OUT and prints, for
# $GITHUB_OUTPUT:
#   conclusion=success|failure|neutral
#   title=<the check run's title>
# A findings file it can't read exits 1 with the reasons, and writes no OUT.

set -euo pipefail

die() { printf 'error: %s\n' "$1" >&2; exit 1; }

findings="" too_large="" limit="" diff="" lcov="" standards="" standards_url="" code_url="" report=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --findings) findings="$2" ;;
    --too-large) too_large="$2" ;;
    --limit) limit="$2" ;;
    --diff) diff="$2" ;;
    --lcov) lcov="$2" ;;
    --standards) standards="$2" ;;
    --standards-url) standards_url="$2" ;;
    --code-url) code_url="$2" ;;
    --report) report="$2" ;;
    *) die "unknown argument: $1" ;;
  esac
  shift 2
done
[[ (-n "$findings" || -n "$too_large") && -n "$standards" && -n "$standards_url" && -n "$code_url" && -n "$report" ]] ||
  die "usage: $0 (--findings FILE | --too-large LINES --limit N) --standards DIR --standards-url URL --code-url URL --report OUT"
[[ -d "$standards" ]] || die "no standards folder at $standards"
tmp="$report.tmp"

# ── Too large to review well: a note instead of a review ──────────────────

if [[ -n "$too_large" ]]; then
  [[ "$too_large" =~ ^[0-9]+$ ]] || die "--too-large takes the diff's changed lines, not $too_large"
  [[ -n "$limit" ]] || die "--too-large needs --limit, the gate's limit"
  [[ "$limit" =~ ^[0-9]+$ ]] || die "--limit takes the gate's limit, not $limit"
  # The limit with its thousands marked: 1500 reads 1,500.
  shown="$limit"
  while [[ "$shown" =~ ^([0-9]+)([0-9]{3})(,.*)?$ ]]; do
    shown="${BASH_REMATCH[1]},${BASH_REMATCH[2]}${BASH_REMATCH[3]}"
  done
  {
    # The marker tells a note from a review (scripts/review-reports.sh); the
    # model's text can't forge it.
    echo "<!-- studio:too-large -->"
    echo "## Automated review"
    echo
    echo "This PR changes $too_large lines, over the $shown one review covers well, so it was not reviewed."
    echo "Split it into smaller PRs: a push that brings this one under the limit gets a review."
  } >"$tmp"
  mv "$tmp" "$report"
  echo "conclusion=neutral"
  echo "title=Too large to review: $too_large changed lines"
  exit 0
fi

[[ -f "$findings" ]] || die "no findings file at $findings"

# ── The findings file's shape ──────────────────────────────────────────────

problems="$(jq -r '
  def str_or_null: . == null or type == "string";
  if type != "object" then "the file is not a JSON object"
  else
    (if (.summary | type) != "string" then "summary must be a string" else empty end),
    (if (.findings | type) != "array" then "findings must be an array"
     else
       .findings | to_entries[] | (.key + 1) as $n | .value |
       if type != "object" then "finding \($n): not an object"
       else
         (if (.severity | IN("blocking", "suggestion", "lesson")) | not
          then "finding \($n): severity must be blocking, suggestion or lesson" else empty end),
         (if (.title | type) != "string" or (.title | test("\\S") | not)
          then "finding \($n): title must be a non-empty string" else empty end),
         (if (.why | type) != "string" or (.why | test("\\S") | not)
          then "finding \($n): why must be a non-empty string" else empty end),
         (if (.path | str_or_null) | not then "finding \($n): path must be a string or null" else empty end),
         (if .line != null and ((.line | type) != "number" or .line < 1 or .line != (.line | floor))
          then "finding \($n): line must be a positive whole number or null" else empty end),
         (if (.standard | str_or_null) | not then "finding \($n): standard must be a string or null" else empty end),
         (if (.upstream | str_or_null) | not then "finding \($n): upstream must be a string or null" else empty end)
       end
     end),
    (if (.earlier | type) != "array" then "earlier must be an array"
     else
       .earlier | to_entries[] | (.key + 1) as $n | .value |
       if type != "object" then "earlier finding \($n): not an object"
       else
         (if (.title | type) != "string" or (.title | test("\\S") | not)
          then "earlier finding \($n): title must be a non-empty string" else empty end),
         (if (.status | IN("fixed", "stands")) | not
          then "earlier finding \($n): status must be fixed or stands" else empty end)
       end
     end)
  end
' "$findings" 2>&1)" || die "the findings file is not JSON: $problems"
[[ -z "$problems" ]] || die "the findings file is malformed:"$'\n'"$problems"

# ── The standards review read: file name → title ──────────────────────────

titles='{}'
for file in "$standards"/*.md; do
  [[ -f "$file" ]] || continue
  name="$(basename "$file")"
  [[ "$name" == README.md ]] && continue
  title="$(sed -n '1s/^# *//p' "$file")"
  titles="$(jq -c --arg name "$name" --arg title "${title:-$name}" '. + {($name): $title}' <<<"$titles")"
done

# ── The report ─────────────────────────────────────────────────────────────

jq -r --argjson titles "$titles" --arg standards_url "$standards_url" --arg code_url "$code_url" '
  # The model wrote this text: no HTML, so no forged marker, and no @mentions.
  def safe: gsub("\r"; "") | gsub("<"; "&lt;") | gsub("@(?<w>[A-Za-z0-9])"; "@​\(.w)");
  def oneline: safe | gsub("\\s+"; " ") | sub("^ "; "") | sub(" $"; "");
  def plural($n; $word): "\($n) \($word)\(if $n == 1 then "" else "s" end)";

  # A path inside the repo links the reviewed commit; any other is only named.
  def where:
    if .path == null then empty
    else
      ((.path | oneline | gsub("`"; "'\''")) + (if .line then ":\(.line)" else "" end)) as $text
      | if (.path | test("^(?!/)(?!.*(^|/)\\.\\.(/|$))[A-Za-z0-9._/@+-]+$"))
        then "[`\($text)`](\($code_url)/\(.path)\(if .line then "#L\(.line)" else "" end))"
        else "`\($text)`"
        end
    end;

  def basis:
    if .standard != null and (.standard | test("^[a-z0-9-]+\\.md$")) and ($titles[.standard] != null) then
      "Standard: [\($titles[.standard] | safe)](\($standards_url)/\(.standard))"
    elif .upstream != null and (.upstream | test("^https://[^\\s()<>\\[\\]]+$")) then
      "Upstream: <\(.upstream)>" +
        (if .standard != null then " (it cited `\(.standard | oneline | gsub("`"; "'\''"))`, which is not a standard)" else "" end)
    else
      "No standard yet." +
        (if .standard != null then " It cited `\(.standard | oneline | gsub("`"; "'\''"))`, which is not a standard." else "" end) +
        (if .upstream != null then " Its upstream link was not a plain https URL." else "" end)
    end;

  def item:
    "1. **\(.title | oneline)**" + ([where] | if length > 0 then " at " + .[0] else "" end) + "\n" +
    (.why | safe | sub("^\\s+"; "") | sub("\\s+$"; "") | split("\n") | map(if test("\\S") then "   " + . else "" end) | join("\n")) + "\n\n" +
    "   " + basis + "\n";

  def section($severity; $heading):
    [.findings[] | select(.severity == $severity)] as $these
    | if ($these | length) == 0 then empty
      else "### \($heading)\n\n" + ($these | map(item) | join("\n"))
      end;

  [.findings[] | select(.severity == "blocking")] as $blocking
  | [.findings[] | select(.severity == "suggestion")] as $suggestions
  | [.findings[] | select(.severity == "lesson")] as $lessons
  | "## Automated review\n",
    (if (.findings | length) == 0 then "No findings.\n"
     else "\(plural($blocking | length; "blocking finding")), \(plural($suggestions | length; "suggestion")), \(plural($lessons | length; "lesson")).\n"
     end),
    (.summary | safe | sub("^\\s+"; "") | sub("\\s+$"; "") | if . == "" then empty else . + "\n" end),
    section("blocking"; "Blocking"),
    section("suggestion"; "Suggestions"),
    section("lesson"; "Lessons"),
    (if (.earlier | length) == 0 then empty
     else "### Earlier findings\n\n" +
       ([(.earlier[] | select(.status == "fixed") | "- Fixed: \(.title | oneline)"),
         (.earlier[] | select(.status == "stands") | "- Still stands: \(.title | oneline)")] | join("\n")) + "\n"
     end),
    (if ($blocking | length) > 0
     then "A blocking finding fails `automated review`. The check is not required: you merge, and may overrule it."
     else empty end)
' "$findings" >"$tmp"

# ── Coverage of the changed lines ──────────────────────────────────────────
# The lines the diff adds or changes, at the reviewed commit, against the
# lcov the unit gate wrote. The baseline checks ran on the PR's merge commit,
# so a file its base changed too can be a few lines off. A diff path matches
# the same coverage path, or else the longest one that ends with it or that
# it ends with: coverage is from the project's root, which in the studio
# repo is template/.

if [[ -n "$diff" ]]; then
  [[ -f "$diff" ]] || die "no diff at $diff"
  # One blank line between the report so far and the coverage.
  printf '%s\n\n' "$(cat "$tmp")" >"$tmp.body" && mv "$tmp.body" "$tmp"
  if [[ -z "$lcov" || ! -s "$lcov" ]]; then
    echo "**Coverage of the changed lines:** not known: the baseline checks uploaded no line coverage." >>"$tmp"
  else
    awk '
      # The lcov: hits[path SUBSEP line].
      FNR == NR {
        if (/^SF:/) { sf = substr($0, 4); sub(/^\.\//, "", sf); files[sf] = 1 }
        else if (/^DA:/) { split(substr($0, 4), da, ","); hits[sf SUBSEP da[1]] = da[2] }
        next
      }
      # The diff: each added line at its number in the new file.
      /^diff --git / { path = ""; hunk = 0; next }
      !hunk && /^\+\+\+ / { path = substr($0, 5); sub(/^b\//, "", path); if (path == "/dev/null") path = ""; next }
      /^@@ / { hunk = 1; split($3, r, ","); line = substr(r[1], 2) + 0; next }
      !hunk { next }
      /^\+/ { if (path != "") added[path, line] = 1; line++; next }
      /^ / { line++; next }
      END {
        for (key in added) {
          split(key, k, SUBSEP)
          # The exact path, or else the longest that one path ends with.
          match_path = ""
          if (k[1] in files) match_path = k[1]
          else
            for (sf in files)
              if ((substr(k[1], length(k[1]) - length(sf)) == "/" sf || substr(sf, length(sf) - length(k[1])) == "/" k[1]) &&
                  length(sf) > length(match_path)) match_path = sf
          if (match_path == "" || !((match_path SUBSEP k[2]) in hits)) continue
          measured++
          if (hits[match_path SUBSEP k[2]] + 0 > 0) ran++
          else missed[k[1]] = missed[k[1]] " " k[2]
        }
        if (measured == 0) { print "**Coverage of the changed lines:** none of them is code the unit tests measure."; exit }
        printf "**Coverage of the changed lines:** %d of the %d the unit tests measure ran (%d%%).\n", ran, measured, int(100 * ran / measured)
        first = 1
        for (p in missed) {
          n = split(substr(missed[p], 2), nums, " ")
          # Sort the line numbers, then collapse runs into ranges.
          for (i = 2; i <= n; i++) { v = nums[i] + 0; for (j = i - 1; j >= 1 && nums[j] + 0 > v; j--) nums[j + 1] = nums[j]; nums[j + 1] = v }
          out = ""; start = nums[1] + 0; prev = start
          for (i = 2; i <= n + 1; i++) {
            v = (i <= n) ? nums[i] + 0 : -1
            if (v == prev + 1) { prev = v; continue }
            out = out (out == "" ? "" : ", ") (start == prev ? start : start "–" prev)
            start = v; prev = v
          }
          gsub(/[`<]/, "", p)
          if (first) { print ""; first = 0 }
          printf "- `%s`: line%s %s never ran\n", p, (n == 1 ? "" : "s"), out
        }
      }
    ' "$lcov" "$diff" >>"$tmp"
  fi
fi
mv "$tmp" "$report"

blocking="$(jq '[.findings[] | select(.severity == "blocking")] | length' "$findings")"
total="$(jq '.findings | length' "$findings")"
if ((blocking > 0)); then
  echo "conclusion=failure"
  echo "title=$blocking blocking of $total finding$([[ $total == 1 ]] || echo s)"
else
  echo "conclusion=success"
  if ((total == 0)); then
    echo "title=No findings"
  else
    echo "title=No blocking findings, $total in all"
  fi
fi
