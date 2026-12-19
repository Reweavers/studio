#!/usr/bin/env bash
#
# The loose-ends tally: counts every loose end in the studio repo and every
# project from what scripts/loose-ends-gather.sh found, and writes the
# loose-ends issue's body and, when one is due, the Monday comment.
# Model-free, and it reads and posts nothing: the workflow does both.
#
# The body opens with its refresh date and the command that restarts the
# clocks, then a table of the 13 kinds (docs/spec.md, "Loose ends") against
# the studio repo and each project, each count linking its search, then each
# loose end, and last a collapsed JSON block for agents. A kind whose task
# isn't built yet counts zero. The JSON block lists only the cells that
# aren't zero, with at most 50 loose ends each, so the body stays under
# GitHub's 65,536 characters. A cell is "–" where the kind can't happen:
# projects carry no clock, and the studio repo no stamp.
#
# The JSON block also keeps the week's first totals and the week before's,
# which is how the Monday comment knows the change since last week: each
# run reads them back from --previous, the issue's body as it stands.
#
# A comment is due on a Monday (UTC) when some count isn't zero and the
# studio app hasn't commented on the issue since Monday 00:00 UTC
# (--app-commented, the time of its latest comment there, empty for none).
#
# Usage:
#   scripts/loose-ends-tally.sh --found FILE --app LOGIN [--human LOGIN] \
#     --expires YYYY-MM-DD --now YYYY-MM-DDTHH:MM:SSZ \
#     [--previous FILE] [--app-commented YYYY-MM-DDTHH:MM:SSZ] \
#     --body OUT --comment OUT
#
# --app is the studio app's login, `<slug>[bot]`. --human, if given, is
# mentioned in the comment so it notifies them. --expires is the
# organisation variable CLAUDE_CODE_OAUTH_TOKEN_EXPIRES: "Renewals due"
# counts the token from 30 days before it, and counts it too when the date
# is empty or not a date. It writes the body to OUT, the comment to its OUT
# only when one is due, and prints, for $GITHUB_OUTPUT:
#   comment=yes|no
#   total=<every loose end>
# A found file it can't read exits 1 with the reason, and writes nothing.
#
# The found file, one entry per repo, the studio repo first:
#
#   { "org": "…", "studio": "studio",
#     "repos": [ { "name": "…", "project": true | false,
#       "open": [ { "type": "issue" | "pr", "url", "title", "created",
#                   "draft": bool, "author": "login", "head": "branch" | null,
#                   "labels": ["…"],
#                   "last_comment": { "author", "body" } | null } ],
#       "workflows": [ { "name", "url", "state" } ],
#       "scheduled_failures": [ { "url", "title", "created" } ],
#       "alerts": [ { "url", "title", "created" } ],
#       projects only:
#       "issue_runs": <issues.yml runs queued, waiting or in progress>,
#       "behind": null | { "since": "<oldest studio commit it lacks>" | null } } ] }
#
# Every time is ISO 8601 in UTC to the second, as GitHub gives it.

set -euo pipefail

die() { printf 'error: %s\n' "$1" >&2; exit 1; }

found="" app="" human="" expires="" now="" previous="" app_commented="" body="" comment=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --found) found="$2" ;;
    --app) app="$2" ;;
    --human) human="$2" ;;
    --expires) expires="$2" ;;
    --now) now="$2" ;;
    --previous) previous="$2" ;;
    --app-commented) app_commented="$2" ;;
    --body) body="$2" ;;
    --comment) comment="$2" ;;
    *) die "unknown argument: $1" ;;
  esac
  shift 2 || die "$1 needs a value"
done

time_re='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$'
[[ -n "$found" && -f "$found" ]] || die "no found file at '$found'"
[[ -n "$app" ]] || die "--app is required"
[[ "$now" =~ $time_re ]] || die "--now must be YYYY-MM-DDTHH:MM:SSZ, not '$now'"
[[ -z "$app_commented" || "$app_commented" =~ $time_re ]] ||
  die "--app-commented must be YYYY-MM-DDTHH:MM:SSZ or empty, not '$app_commented'"
[[ -n "$body" && -n "$comment" ]] || die "--body and --comment are required"
jq -e 'type == "object" and (.repos | type) == "array"' "$found" >/dev/null 2>&1 ||
  die "the found file isn't JSON with a repos list"

# The JSON block of the issue's body as it stands, or {}.
previous_json='{}'
if [[ -n "$previous" && -s "$previous" ]]; then
  block="$(awk '/^```json$/ { f = 1; next } f && /^```$/ { exit } f' "$previous")"
  previous_json="$(jq -c 'if type == "object" then . else {} end' 2>/dev/null <<<"$block")" || previous_json='{}'
  [[ -n "$previous_json" ]] || previous_json='{}'
fi

tmp="$(mktemp "${TMPDIR:-/tmp}/loose-ends-tally.XXXXXX")"
trap 'rm -f "$tmp"' EXIT

jq --arg app "$app" --arg human "$human" --arg expires "$expires" --arg now "$now" \
  --arg commented "$app_commented" --argjson previous "$previous_json" '
  def kinds: [
    {id: "waiting",          name: "Waiting on the human",                rows: "all",      built: true},
    {id: "awaiting_review",  name: "Agent PRs awaiting review",           rows: "all",      built: true},
    {id: "questions",        name: "Questions",                           rows: "all",      built: true},
    {id: "stale_claims",     name: "Stale claims",                        rows: "projects", built: true},
    {id: "failures",         name: "Failures with no follow-up",          rows: "all",      built: true},
    {id: "failed_scheduled", name: "Failed runs with nowhere to comment", rows: "studio",   built: true},
    {id: "sharpen_held",     name: "Sharpen held",                        rows: "studio",   built: true},
    {id: "ratchet_skips",    name: "Ratchet skips",                       rows: "projects", built: false},
    {id: "schedules_off",    name: "Schedules switched off",              rows: "studio",   built: true},
    {id: "upgrade_held",     name: "Upgrade held",                        rows: "studio",   built: false},
    {id: "behind",           name: "Behind the template",                 rows: "projects", built: true},
    {id: "alerts",           name: "Security alerts",                     rows: "all",      built: true},
    {id: "renewals",         name: "Renewals due",                        rows: "studio",   built: true}
  ];

  def day: 86400;
  def secs: fromdateiso8601;
  ($now | secs) as $t
  | (($t / day | floor) * day) as $today
  | ($t | gmtime | .[6]) as $weekday
  | ($today - ((($weekday + 6) % 7) * day)) as $monday
  | ($monday | todate[0:10]) as $week
  | def age: ($t - (. | secs)) / day | floor;
    # A login, as GraphQL gives an app (`slug`) or REST does (`slug[bot]`).
    def bare: (. // "") | ascii_downcase | sub("\\[bot\\]$"; "");
    ($app | bare) as $slug
  | def by_app: $slug != "" and bare == $slug;
    def plural($n; $word): "\($n) \($word)\(if $n == 1 then "" else "s" end)";
    # Text from issues and PRs: no HTML, no @mentions, no Markdown that
    # breaks a link or a table.
    def safe: gsub("[\r\n]+"; " ") | gsub("<"; "&lt;")
      | gsub("@(?<w>[A-Za-z0-9])"; "@​\(.w)")
      | gsub("(?<c>[\\[\\]|`*_\\\\])"; "\\\(.c)");
    .org as $org | .studio as $studio
  | def repo_url($r): "https://github.com/\($org)/\($r.name)";
    def search($r; $q): "\(repo_url($r))/issues?q=\($q | @uri)";
    def need($r; $field):
      if $r | has($field) then $r[$field]
      else error("\($r.name): the found file has no \($field)") end;
    def labelled($l): (.labels // []) | index($l) != null;
    def applies($k; $r):
      $k.rows == "all" or ($k.rows == "studio" and ($r.project | not))
      or ($k.rows == "projects" and $r.project);

    # The renewal: the token from 30 days before its expiry date.
    ($expires | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$")) as $dated
  | (if $dated then (($expires + "T00:00:00Z" | secs) - $today) / day | floor else null end) as $left
  | (if $dated | not then "CLAUDE_CODE_OAUTH_TOKEN has no expiry date: set CLAUDE_CODE_OAUTH_TOKEN_EXPIRES"
     elif $left > 0 then "CLAUDE_CODE_OAUTH_TOKEN expires in \(plural($left; "day")), on \($expires)"
     elif $left == 0 then "CLAUDE_CODE_OAUTH_TOKEN expires today, \($expires)"
     else "CLAUDE_CODE_OAUTH_TOKEN expired \(plural(- $left; "day")) ago, on \($expires)" end) as $renewal

  # One cell: the count, the search it links, the loose ends and a note.
  | def cell($k; $r):
      if ($k.built | not) then {count: 0, items: []}
      else
        (if $k.id == "waiting" then
           {search: search($r; "is:open label:ready-for-human"),
            items: need($r; "open") | map(select(labelled("ready-for-human")))}
         elif $k.id == "awaiting_review" then
           {search: search($r; "is:pr is:open draft:false author:app/\($slug)"),
            items: need($r; "open") | map(select(.type == "pr" and (.draft | not) and (.author | by_app)))}
         elif $k.id == "questions" then
           {search: search($r; "is:issue is:open label:needs-info"),
            items: need($r; "open") | map(select(.type == "issue" and labelled("needs-info")))}
         elif $k.id == "stale_claims" then
           {search: search($r; "is:issue is:open label:agent-working"),
            items: (if need($r; "issue_runs") > 0 then []
                    else need($r; "open") | map(select(.type == "issue" and labelled("agent-working"))) end)}
         elif $k.id == "failures" then
           {search: search($r; "is:open commenter:app/\($slug)"),
            items: need($r; "open") | map(select(.last_comment != null and (.last_comment.author | by_app)
              and (.last_comment.body // "" | contains("<!-- studio:failure -->"))))}
         elif $k.id == "failed_scheduled" then
           {search: "\(repo_url($r))/actions?query=\("event:schedule is:failure" | @uri)",
            items: need($r; "scheduled_failures") | map(select((.created | age) < 7))}
         elif $k.id == "sharpen_held" then
           {search: "\(repo_url($r))/pulls?q=\("is:pr is:open head:studio/sharpen" | @uri)",
            items: need($r; "open") | map(select(.type == "pr" and (.author | by_app) and .head == "studio/sharpen"
              and $t - (.created | secs) > 7 * day))}
         elif $k.id == "schedules_off" then
           {search: "\(repo_url($r))/actions",
            items: need($r; "workflows") | map(select(.state == "disabled_inactivity") | {url, title: .name})}
         elif $k.id == "behind" then
           {search: "\(repo_url($r))/pulls?q=\("is:pr is:open head:studio/upgrade" | @uri)",
            items: (need($r; "behind") as $b
              | if $b == null then []
                else [{url: "\(repo_url($r))/pulls?q=\("is:pr head:studio/upgrade" | @uri)",
                       title: "\($r.name) is behind the template", created: $b.since}] end)}
         elif $k.id == "alerts" then
           {search: "\(repo_url($r))/security/dependabot", items: need($r; "alerts")}
         elif $k.id == "renewals" then
           {search: "https://github.com/\($org)/\($studio)/blob/main/docs/org-secrets-and-variables.md#renewing-the-claude-token",
            items: (if ($dated | not) or $left <= 30
                    then [{url: "https://github.com/organizations/\($org)/settings/variables/actions", title: $renewal}]
                    else [] end)}
         else error("no rule for \($k.id)") end)
        | .count = (.items | length)
        | .note = (
            if .count == 0 then null
            elif $k.id == "awaiting_review" then "oldest \(plural([.items[].created | age] | max; "day"))"
            elif $k.id == "sharpen_held" then "open \(plural([.items[].created | age] | max; "day"))"
            elif $k.id == "behind" then
              (.items[0].created | if . == null then "stamp names no commit on main" else "\(plural(age; "day")) behind" end)
            elif $k.id == "renewals" and $dated then
              (if $left >= 0 then "\(plural($left; "day")) left" else "expired" end)
            else null end)
        | .items |= map({url, title})
      end;

    .repos as $repos
  | [kinds[] as $k
     | $k + {repos: [$repos[] as $r | select(applies($k; $r)) | {name: $r.name} + cell($k; $r)]}
     | .total = ([.repos[].count] | add // 0)] as $tally
  | ([$tally[].total] | add) as $total
  | ([$tally[] | {key: .id, value: .total}] | from_entries) as $totals

  # The week: its first totals, and the week before, kept in the JSON.
  | ($previous.weeks // {}) as $weeks
  | (if ($weeks.this.of // "") == $week then $weeks
     else {this: {of: $week, totals: ($totals + {all: $total})}, last: $weeks.this} end) as $weeks
  | ($weekday == 1 and $total > 0 and ($commented == "" or ($commented | secs) < $monday)) as $due

  | def cellmd($k; $name):
      ([$k.repos[] | select(.name == $name)] | first) as $c
      | if $c == null then "–"
        elif $c.search == null then "\($c.count)"
        else "[\($c.count)](\($c.search))" + (if $c.note then ", \($c.note)" else "" end) end;
    def kindname: .name + (if .built then "" else " (not built yet)" end);
    ([$repos[].name]) as $names
  | {
      head: ([
        "**Refreshed \($now[0:10]) \($now[11:16]) UTC.** If that is more than a day ago, the clocks have stopped: run `scripts/wake.sh` from the studio repo to restart them.",
        "",
        "**\(plural($total; "loose end"))** across the studio repo and \(plural($names | length - 1; "project")). Each count links its search; [Loose ends](https://github.com/\($org)/\($studio)/blob/main/docs/spec.md#loose-ends) in the spec says what each kind is.",
        "",
        "| Loose end | \($names | join(" | ")) | Total |",
        "| --- |\($names | map(" ---: |") | join("")) ---: |",
        ($tally[] as $k | "| \($k | kindname) | \([$names[] as $n | cellmd($k; $n)] | join(" | ")) | \($k.total) |"),
        "| **All** | \([$names[] as $n | [$tally[].repos[] | select(.name == $n) | .count] | add // 0 | tostring] | join(" | ")) | **\($total)** |",
        (if $total == 0 then empty else
          "",
          "### Each one",
          ($tally[] | select(.total > 0) as $k
           | "",
             "**\($k.name)**",
             "",
             ([$k.repos[] as $c | $c.items[] | "- \($c.name): [\(.title | safe)](\(.url))"]
              | if length > 20 then .[0:20] + ["- and \(length - 20) more"] else . end | .[]))
        end)
      ] | join("\n")),
      json: {
        refreshed: $now, expires: $expires, total: $total,
        kinds: [$tally[] | {id, name, built, total,
          repos: [.repos[] | select(.count > 0) | {name, count, search, items: .items[0:50]}]}],
        weeks: $weeks
      },
      comment: (if $due | not then null else
        ($weeks.last) as $last
        | ([
            ((if $human != "" then "@\($human) " else "" end)
             + "**\(plural($total; "loose end"))** this week"
             + (if $last == null then ", with no earlier week to compare."
                else (($total - $last.totals.all) as $d
                  | if $d > 0 then ", up \($d) since the week of \($last.of)."
                    elif $d < 0 then ", down \(- $d) since the week of \($last.of)."
                    else ", the same as the week of \($last.of)." end) end)
             + " Each one is in the issue above."),
            "",
            "| Loose end | Now | Change |",
            "| --- | ---: | ---: |",
            ($tally[] | select(.built) | (.total - ($last.totals[.id] // 0)) as $d
             | select(.total > 0 or $d != 0)
             | "| \(.name) | \(.total) | \(if $last == null then "–" elif $d > 0 then "+\($d)" elif $d < 0 then "−\(- $d)" else "0" end) |")
          ] | join("\n"))
        end)
    }
' "$found" >"$tmp" 2>&1 || die "the found file can't be tallied: $(sed 's/^jq: error ([^)]*): //' "$tmp")"

{
  jq -r .head "$tmp"
  echo
  echo '<details><summary>For agents: every loose end as JSON</summary>'
  echo
  echo '```json'
  jq .json "$tmp"
  echo '```'
  echo
  echo '</details>'
} >"$body"

rm -f "$comment"
if [[ "$(jq -r '.comment != null' "$tmp")" == true ]]; then
  jq -r .comment "$tmp" >"$comment"
  echo "comment=yes"
else
  echo "comment=no"
fi
echo "total=$(jq .json.total "$tmp")"
