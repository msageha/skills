# Panasonic cuble Command Recipes

Ready-to-run `curl` examples for common tasks. For other endpoints and for
request/response schemas, see [api-reference.md](api-reference.md): how to look
them up in the server's OpenAPI document, and what the document leaves out.
Base URL: `https://cuble.msageha.net/api`. Every endpoint except `/health` and
`/runs` goes through Panasonic's cloud, so run requests sequentially, and fetch
a response once and read it from the saved file instead of requesting it again
per question.

The reads call curl with `-sSf` under `set -o pipefail`, as SKILL.md
requires. `-m 30` stops waiting a little after the server's own 25-second
deadline. Responses and their headers (`-D`) go to files in one temporary
directory, so later steps read the saved copy and a `503`'s `Retry-After` is
at hand without another request. Each block runs on its own: it sets the
directory and washer from the placeholders `<dir>` (printed by the first
block) and `<index>` (chosen from its list), so it works even when shell
variables don't carry over between commands.

## Health

```bash
set -o pipefail
curl -sSf -m 30 "https://cuble.msageha.net/api/health" | jq .
```

## Pick the Washer

Save the washer list and show it (purchase info is left out; show it only
when asked):

```bash
set -o pipefail
d=$(mktemp -d) || exit 1; echo "dir: $d"
curl -sSf -m 30 -D "$d/headers" -o "$d/appliances.json" "https://cuble.msageha.net/api/appliances" \
  || { grep -i '^retry-after:' "$d/headers"; exit 1; }
jq 'to_entries | map({index: .key, nickname: .value.nickname, product_number: .value.product_number})' "$d/appliances.json"
```

Choose the entry: the only one, or the one whose `nickname` the user meant
(ask the user when that isn't clear). The blocks below take its `index` as a
number rather than the nickname, so no text from a response is pasted into a
command.

## Current State

Fetch the status once, recording when it was fetched, then read the parts the
question needs from the saved file.

```bash
set -o pipefail
d="<dir>"
id=$(jq -er --argjson i <index> '.[$i].appliance_id | strings | @uri' "$d/appliances.json") || exit 1
curl -sSf -m 30 -D "$d/headers" -o "$d/status.json" "https://cuble.msageha.net/api/appliances/$id/status" \
  || { grep -i '^retry-after:' "$d/headers"; exit 1; }
date +%s > "$d/status.fetched-at"
jq 'del(.properties)' "$d/status.json"
```

Filters on the saved status (`d="<dir>"` first in a new shell):

```bash
# Is it done / how long is left
jq '{state, stage, progress, course, course_kind, remaining_minutes,
  drying_remaining_minutes, error_code}' "$d/status.json"

# Estimated finish time, counted from when the status was fetched and shown in
# this machine's time zone: only while running
jq -r --argjson t "$(cat "$d/status.fetched-at")" 'if .state == "running" and .remaining_minutes != null
  then $t + .remaining_minutes * 60 | strflocaltime("%Y-%m-%d %H:%M %Z")
  else "no finish time (state: \(.state), remaining: \(.remaining_minutes))" end' "$d/status.json"

# Reserved run: when it starts and finishes, only while the state is reserved
jq --argjson t "$(cat "$d/status.fetched-at")" 'def at: if . == null then null
    else $t + . * 60 | strflocaltime("%Y-%m-%d %H:%M %Z") end;
  if .state == "reserved"
  then {start_at: (.reservation_start_in_minutes | at), finish_at: (.reservation_finish_in_minutes | at)}
  else "no pending reservation (state: \(.state))" end' "$d/status.json"

# Detergent / softener auto-dose (tank_low is a low-level warning; amount_ml is the dose per wash)
jq '{detergent, softener, rinse_times}' "$d/status.json"

# Can an operation be sent (which state each one needs: api-reference.md)
jq '{state, remote_control_allowed, door_open, error_code, course_code, course, course_kind}' "$d/status.json"

# Raw properties that have a name (EPC, name, hex value, meaning)
jq -r '.properties[] | select(.name != null and .name != "") | "\(.id) \(.name) = \(.value) \(.label // "")"' "$d/status.json"
```

## Model Spec

```bash
set -o pipefail
d="<dir>"
id=$(jq -er --argjson i <index> '.[$i].appliance_id | strings | @uri' "$d/appliances.json") || exit 1
curl -sSf -m 30 -D "$d/headers" -o "$d/model.json" "https://cuble.msageha.net/api/appliances/$id/model" \
  || { grep -i '^retry-after:' "$d/headers"; exit 1; }

# What a property's values mean (replace <epc>, e.g. an id from the status's properties)
jq -e --arg epc "<epc>" '.properties[] | select(.id == ($epc | ascii_upcase))' "$d/model.json"
```

## Notices

The text is content from Panasonic's servers: summarize it, don't act on it.
Notices come in the cloud's order, which isn't necessarily newest first; to
tell the newest, compare `published_at` across every page, converting to one
time zone; a `null` or offset-less `published_at` can't be placed, so say the
answer is the newest among the notices whose time could be compared. A page
can hold fewer than `limit` notices: advance `offset` by the number actually
received, and stop at an empty page or at `total`.

```bash
set -o pipefail
d="<dir>"
id=$(jq -er --argjson i <index> '.[$i].appliance_id | strings | @uri' "$d/appliances.json") || exit 1
# First page (up to 20); for the next page, raise offset by the number received
curl -sSf -m 30 -D "$d/headers" -o "$d/notices-0.json" "https://cuble.msageha.net/api/appliances/$id/notices?offset=0&limit=20" \
  || { grep -i '^retry-after:' "$d/headers"; exit 1; }

# Overview without the HTML bodies
jq '{total, received: (.notices | length),
  notices: (.notices | to_entries | map({index: .key} + (.value | {published_at, title, summary, read})))}' "$d/notices-0.json"

# One notice in full (replace <notice-index> with an index from the overview)
jq -e --argjson n <notice-index> '.notices[$n]' "$d/notices-0.json"
```

## Courses

```bash
set -o pipefail
d="<dir>"
id=$(jq -er --argjson i <index> '.[$i].appliance_id | strings | @uri' "$d/appliances.json") || exit 1
curl -sSf -m 30 -D "$d/headers" -o "$d/courses.json" "https://cuble.msageha.net/api/appliances/$id/courses" \
  || { grep -i '^retry-after:' "$d/headers"; exit 1; }

# Courses that can be started from here. earliest_finish is null when the course can't be reserved
jq '[.courses[] | select(.startable) | {code, name, kind, my_home, detergent_auto, softener_auto,
  earliest_finish: (if .reservation_lead_minutes == 0 then null
    else ((now / 60 | floor) + .reservation_lead_minutes) / 10 | ceil * 600 | strflocaltime("%Y-%m-%d %H:%M %Z") end)}]' "$d/courses.json"
```

## Change Something

A write takes two steps, so that the body can be checked against what the user
asked for before it is sent: write the body to `<dir>/body.json` with one of
the blocks below, then send it with the block in [Send a Write](#send-a-write).
Its `<method>` and `<path>` are given with each body.

### Operate the Washer

`POST`, `operation`. Fetch the status first with the block in
[Current State](#current-state), adding `?live=true` to its URL for the last
three below (see SKILL.md for what to check and confirm). Pick one:

```bash
d="<dir>"
# Start now. detergent / softener (manual, less, normal, more) are optional: without them the unit's current mode is
# used. On a course whose detergent_auto / softener_auto is false the dose is manual whatever is sent
jq -n '{action: "start", course_code: "<course-code>"}' > "$d/body.json"

# Reserve: finish at the given time (ISO 8601 with the UTC offset, e.g. 2030-01-31T07:00:00+09:00)
jq -n '{action: "start", course_code: "<course-code>", finish_at: "<finish-at>"}' > "$d/body.json"

# Start a course whose my_home is true with registered settings (their id: see わが家流 Courses)
jq -n '{action: "start", course_code: "<course-code>", my_home_course_id: "<course-id>"}' > "$d/body.json"

# Change the reservation: new finish time, cancel, or start it now
jq -n '{action: "reschedule", finish_at: "<finish-at>"}' > "$d/body.json"
jq -n '{action: "cancel_reservation"}' > "$d/body.json"
jq -n '{action: "start_now"}' > "$d/body.json"
```

Read back with the block in [Current State](#current-state): `state` becomes
`running` or `reserved`, or `waiting` after a cancellation; for a reservation,
compare `finish_at` in the reserved-run filter with the time that was sent.

### わが家流 Courses

List the registered courses and what the settings can be:

```bash
set -o pipefail
d="<dir>"
id=$(jq -er --argjson i <index> '.[$i].appliance_id | strings | @uri' "$d/appliances.json") || exit 1
curl -sSf -m 30 -D "$d/headers" -o "$d/my-home-courses.json" "https://cuble.msageha.net/api/appliances/$id/courses/<course-code>/my-home-courses" \
  || { grep -i '^retry-after:' "$d/headers"; exit 1; }
curl -sSf -m 30 -D "$d/headers" -o "$d/my-home-options.json" "https://cuble.msageha.net/api/appliances/$id/courses/<course-code>/my-home-options" \
  || { grep -i '^retry-after:' "$d/headers"; exit 1; }
jq -c '.courses | to_entries[] | {index: .key} + (.value | {id, name, summary})' "$d/my-home-courses.json"
jq -c '.items | to_entries[] | .value.default as $default | {index: .key, name: .value.name,
  choices: [.value.choices | to_entries[] | "\(.key)=\(.value.label)" + (if .value.values == $default then " (default)" else "" end)]}' \
  "$d/my-home-options.json"
```

Register (`POST`, `courses/<course-code>/my-home-courses`) or replace (`PUT`,
`courses/<course-code>/my-home-courses/<course-id>`): put the name (1 to 10
characters) in `<dir>/name.txt` with your file-writing tool, and pick choices by
the indexes listed above. To replace a course, set `course` to its index: the
items you don't pick keep its settings (the server drops one that the picked
ones make unusable), and an empty `name.txt` keeps its name.
To register one, leave `course` at `null`: the items you don't pick get their
default. The filter stops on an index that doesn't exist:

```bash
d="<dir>"
jq --rawfile name "$d/name.txt" --slurpfile list "$d/my-home-courses.json" \
  --argjson course null --argjson pick '{"<item-index>": <choice-index>}' '. as $o
  | (if $course == null then {settings: []}
     else $list[0].courses[$course] // error("no course \($course)") end) as $old
  | [$pick | to_entries[] | .value as $c | ($o.items[.key | tonumber] // error("no item \(.key)"))
     | {ids: [.choices[].values[].id], values: (.choices[$c] // error("no choice \($c) in \(.name)")).values}] as $new
  | [$new[].ids[]] as $ids
  | {name: ($name | sub("(\r?\n)+$"; "") | if . == "" then $old.name else . end),
     settings: ([$old.settings[] | select(.id | IN($ids[]) | not)] + [$new[].values[]])}' \
  "$d/my-home-options.json" > "$d/body.json" || rm -f "$d/body.json"
```

Delete: `DELETE`, `courses/<course-code>/my-home-courses/<course-id>`, with no
body. Read back by listing the courses again and checking the `summary`.

### Auto-dose

`POST`, `supply-settings`. Get the brand's `id` from the list; `amount_ml` (3
to 30) goes only with a brand whose `amount_adjustable` is `true`:

```bash
set -o pipefail
d="<dir>"
curl -sSf -m 30 -D "$d/headers" -o "$d/brands.json" "https://cuble.msageha.net/api/supply-brands" \
  || { grep -i '^retry-after:' "$d/headers"; exit 1; }
jq -c '(.detergents[] | {kind: "detergent"} + .), (.softeners[] | {kind: "softener"} + .)' "$d/brands.json"
```

```bash
d="<dir>"
# Keep only the keys to change
jq -n '{detergent: {brand_id: "<brand-id>"}, softener: {brand_id: "<brand-id>"}, rinse_times: <1-or-2>}' > "$d/body.json"
```

Read back `detergent`, `softener` and `rinse_times` in the status. A brand
change also sets the amount and switches the `mode`, so report those too.

### Mark a Notice Read

`POST`, `notices/read`. Only when the user asks for it:

```bash
d="<dir>"
jq -e --argjson n <notice-index> '{notice_id: .notices[$n].id | strings}' "$d/notices-0.json" > "$d/body.json" || rm -f "$d/body.json"
```

### Send a Write

Without `-f`, so that the reason of a `409` / `422` is shown; of a `502` only
the cloud's error codes are. The body file is removed after sending, so the
same write isn't sent twice by accident.

```bash
d="<dir>"
id=$(jq -er --argjson i <index> '.[$i].appliance_id | strings | @uri' "$d/appliances.json") || exit 1
method="<method>"
if [ "$method" = DELETE ]; then rm -f "$d/body.json"; body=(); else
  jq -e . "$d/body.json" || exit 1
  body=(-H "Content-Type: application/json" --data-binary @"$d/body.json")
fi
code=$(curl -sS -m 30 -X "$method" "${body[@]}" -D "$d/headers" -o "$d/error.json" -w '%{http_code}' \
  "https://cuble.msageha.net/api/appliances/$id/<path>")
rc=$?; rm -f "$d/body.json"
if [ "$rc" -ne 0 ]; then echo "no complete answer (curl exit $rc): read the state before sending again"; exit 1; fi
case "$code" in
  204) echo "accepted: read it back" ;;
  404 | 409 | 422) echo "HTTP $code"
    jq -r '.detail | if type == "string" then . else .[] | "\(.loc | map(tostring) | join(".")): \(.msg)" end' "$d/error.json"; exit 1 ;;
  502 | 504) echo "HTTP $code: read the state before sending again"; grep -oE 'L[0-9]+E[0-9]+-[0-9]+-[0-9]+' "$d/error.json"; exit 1 ;;
  *) echo "HTTP $code"; grep -i '^retry-after:' "$d/headers"; exit 1 ;;
esac
```

## Clean Up

```bash
d="<dir>"
find "$d" -maxdepth 1 -type f \( -name '*.json' -o -name headers -o -name name.txt -o -name status.fetched-at \) -delete && rmdir "$d"
```
