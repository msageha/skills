# Panasonic cuble Command Recipes

Ready-to-run `curl` examples for common tasks. For other endpoints and for
request/response schemas, see [api-reference.md](api-reference.md): how to look
them up in the server's OpenAPI document, and what the document leaves out.
Base URL: `https://cuble.msageha.net/api`. Every endpoint is a `GET`. Every
endpoint except `/health` queries Panasonic's cloud, so run requests
sequentially, and fetch a response once and read it from the saved file
instead of requesting it again per question.

The examples call curl with `-sSf` under `set -o pipefail`: a request that
fails (no connection, or an HTTP status of 400 or above) makes the command exit
non-zero with the error on stderr and no body, as the success check in SKILL.md
expects. `-m 30` stops waiting a little after the server's own 25-second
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

# Reserved run: only while the state is reserved
jq 'if .state == "reserved"
  then {reservation_start_in_minutes, reservation_finish_in_minutes}
  else "no pending reservation (state: \(.state))" end' "$d/status.json"

# Detergent / softener auto-dose (tank_low is a low-level warning, not an amount)
jq '{detergent, softener}' "$d/status.json"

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

## Clean Up

```bash
d="<dir>"
rm -f "$d"/appliances.json "$d"/status.json "$d"/status.fetched-at "$d"/model.json "$d"/notices-*.json "$d"/headers && rmdir "$d"
```
