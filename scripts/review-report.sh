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
#                     "upstream": "https://…" | null } ] }
#
# Each finding links the standard it names, at the studio commit review read
# (--standards-url), if that file is in --standards; or else its upstream
# doc; or else it says "No standard yet". A standard that isn't there, or an
# upstream that isn't a plain https URL, counts as neither, and the report
# says so. The model's text can't mention anyone or carry HTML, so it can't
# forge the studio's hidden markers.
#
# Usage:
#   scripts/review-report.sh --findings FILE --standards DIR \
#     --standards-url URL --code-url URL --report OUT
#
# --code-url is the blob URL of the reviewed commit, without a trailing
# slash. It writes the report to OUT and prints, for $GITHUB_OUTPUT:
#   conclusion=success|failure
#   title=<the check run's title>
# A findings file it can't read exits 1 with the reasons, and writes no OUT.

set -euo pipefail

die() { printf 'error: %s\n' "$1" >&2; exit 1; }

findings="" standards="" standards_url="" code_url="" report=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --findings) findings="$2" ;;
    --standards) standards="$2" ;;
    --standards-url) standards_url="$2" ;;
    --code-url) code_url="$2" ;;
    --report) report="$2" ;;
    *) die "unknown argument: $1" ;;
  esac
  shift 2
done
[[ -n "$findings" && -n "$standards" && -n "$standards_url" && -n "$code_url" && -n "$report" ]] ||
  die "usage: $0 --findings FILE --standards DIR --standards-url URL --code-url URL --report OUT"
[[ -f "$findings" ]] || die "no findings file at $findings"
[[ -d "$standards" ]] || die "no standards folder at $standards"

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

tmp="$report.tmp"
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
    (if ($blocking | length) > 0
     then "A blocking finding fails `automated review`. The check is not required: you merge, and may overrule it."
     else empty end)
' "$findings" >"$tmp"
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
