# EPGStation Command Recipes

Ready-to-run `curl` examples for common tasks. For other endpoints and for
request/response schemas, see [api-reference.md](api-reference.md): how to look
them up in the server's OpenAPI document, and what the document leaves out. Base URL: `https://epgstation.msageha.net/api`.

The examples call curl with `-sSf` under `set -o pipefail`, as SKILL.md
requires. Free text taken from responses, web pages or other external sources
(names, descriptions, URLs) goes into the request through a file, not pasted
into the command: `jq -n --rawfile v "<text-file>" '($v | sub("\r?\n$"; "")) as $v | <filter>' > "<body-file>"`
builds the body (dropping the file's trailing LF or CRLF), and
`--data-binary @"<body-file>"` sends it; a query value is sent with
`v=$(jq -rn --rawfile v "<text-file>" '$v | sub("(\r?\n)+$"; "")') && curl … --data-urlencode "<name>=$v"`
(dropping all of its trailing LF and CRLF). Build a body whose value holds a quote
or backslash with jq too, since it breaks a JSON literal in `-d '…'`: pass the
value with `--arg <name> '<value>'`. A value holding a `'` would end a single-quoted
argument, so write it to a file with your file-writing tool, not a shell command,
and read it as above.

## Currently Broadcasting

```bash
set -o pipefail
curl -sSf "https://epgstation.msageha.net/api/schedules/broadcasting?isHalfWidth=true" | jq '.[] | {channel: .channel.name, programs: [.programs[] | {name, description, startAt: (.startAt / 1000 + 32400 | strftime("%H:%M")), endAt: (.endAt / 1000 + 32400 | strftime("%H:%M"))}]}'
```

## Channel List

```bash
set -o pipefail
curl -sSf "https://epgstation.msageha.net/api/channels" | jq '.[] | {id, name: .halfWidthName, type: .channelType}'
```

## Channel Schedule

```bash
set -o pipefail
# Today's schedule: startAt (required, Unix ms) = today's 00:00 JST, days=1 covers 24 h from it.
# The response is an array of {channel, programs}; it also includes programs starting at the
# next 00:00, so keep those airing before it
start=$(( ($(date +%s) + 32400) / 86400 * 86400 - 32400 ))000
end=$((start + 86400000))
curl -sSf "https://epgstation.msageha.net/api/schedules/<channel-id>?startAt=$start&days=1&isHalfWidth=true" | jq --argjson start "$start" --argjson end "$end" '[.[].programs[] | select(.startAt < $end and .endAt > $start) | {id, name, description, start: (.startAt / 1000 + 32400 | strftime("%H:%M")), end: (.endAt / 1000 + 32400 | strftime("%H:%M"))}]'
```

## Search Programs

```bash
set -o pipefail
curl -sSf -X POST "https://epgstation.msageha.net/api/schedules/search" \
  -H "Content-Type: application/json" \
  -d '{
    "isHalfWidth": true,
    "limit": 20,
    "option": {
      "keyword": "<keyword>",
      "name": true,
      "description": true,
      "GR": true,
      "BS": true,
      "CS": true,
      "SKY": true
    }
  }' | jq '[.[] | {id, name, channelId, start: (.startAt / 1000 + 32400 | strftime("%Y-%m-%d %H:%M")), end: (.endAt / 1000 + 32400 | strftime("%H:%M")), description}]'
```

## Reserve (by Program ID)

Find the program with Search Programs (above) and take `<program-id>` from it;
when more than one program fits the request, show the candidates and let the
user choose.

```bash
curl -sSf -X POST "https://epgstation.msageha.net/api/reserves" \
  -H "Content-Type: application/json" \
  -d '{"programId": <program-id>, "allowEndLack": true}'
```

## Reserve (by Time)

No program search is needed. When the request doesn't settle the channel or
the time range, confirm them with the user first.

```bash
curl -sSf -X POST "https://epgstation.msageha.net/api/reserves" \
  -H "Content-Type: application/json" \
  -d '{
    "allowEndLack": true,
    "timeSpecifiedOption": {
      "channelId": <channel-id>,
      "startAt": <start-unix-ms>,
      "endAt": <end-unix-ms>,
      "name": "<name>"
    }
  }'
```

## List Reservations

```bash
set -o pipefail
curl -sSf "https://epgstation.msageha.net/api/reserves?isHalfWidth=true&limit=50" | jq '[.reserves[] | {id, name, channelId, start: (.startAt / 1000 + 32400 | strftime("%Y-%m-%d %H:%M")), end: (.endAt / 1000 + 32400 | strftime("%H:%M")), isSkip, isConflict}]'
```

## Delete Reservation

```bash
# Unless the user asked to delete this reservation, confirm first
curl -sSf -X DELETE "https://epgstation.msageha.net/api/reserves/<reserve-id>"
```

## Reservation Counts

```bash
set -o pipefail
curl -sSf "https://epgstation.msageha.net/api/reserves/cnts" | jq .
```

## Currently Recording

```bash
set -o pipefail
curl -sSf "https://epgstation.msageha.net/api/recording?isHalfWidth=true" | jq '[.records[] | {id, name, channelId, start: (.startAt / 1000 + 32400 | strftime("%H:%M")), end: (.endAt / 1000 + 32400 | strftime("%H:%M"))}]'
```

## Disk Space

```bash
set -o pipefail
# Values are bytes; shown in GB (10^9 bytes)
curl -sSf "https://epgstation.msageha.net/api/storages" | jq '[.items[] | {name, available_gb: (.available / 1e9 | floor), used_gb: (.used / 1e9 | floor), total_gb: (.total / 1e9 | floor)}]'
```

## List / Search Recorded Programs

```bash
set -o pipefail
curl -sSf "https://epgstation.msageha.net/api/recorded?isHalfWidth=true&limit=20" | jq '[.records[] | {id, name, channelId, start: (.startAt / 1000 + 32400 | strftime("%Y-%m-%d %H:%M")), isRecording, isProtected}]'

# filtered by keyword
curl -sSf -G "https://epgstation.msageha.net/api/recorded" -d isHalfWidth=true -d limit=20 --data-urlencode 'keyword=<keyword>' | jq '[.records[] | {id, name, start: (.startAt / 1000 + 32400 | strftime("%Y-%m-%d %H:%M"))}]'
```

## Delete / Protect / Unprotect Recorded Program

Deleting a recording is irreversible — unless the user asked to delete this
recording, confirm first, naming it. Read the recording first (the first block)
to name it and see whether it is recording or protected. Don't send the
deletion to a protected recording: the request cancels the recording's encodes
before it fails, so the deletion block checks `isProtected` again right before
it. The deletion, protect and unprotect blocks are separate operations; send
only the one the request asks for.

```bash
set -o pipefail
# The recording to delete (name, whether it is recording or protected, its files)
curl -sSf "https://epgstation.msageha.net/api/recorded/<recorded-id>?isHalfWidth=true" \
  | jq '{name, isRecording, isProtected, videoFiles: [.videoFiles[]? | {id, name}]}'
```

```bash
set -o pipefail
# Delete only if it reads isProtected: false, then read back: 404 shows the record is gone
# (not that the files were removed from disk)
curl -sSf "https://epgstation.msageha.net/api/recorded/<recorded-id>?isHalfWidth=true" \
  | jq -e '.isProtected == false' >/dev/null \
  || { echo "protected, or protection unknown: not deleted"; exit 1; }
curl -sSf -X DELETE "https://epgstation.msageha.net/api/recorded/<recorded-id>" || exit 1
code=$(curl -sS -o /dev/null -w '%{http_code}' "https://epgstation.msageha.net/api/recorded/<recorded-id>?isHalfWidth=true") \
  && [ "$code" = 404 ] \
  || { echo "read-back doesn't show the deletion (HTTP ${code:-none})"; exit 1; }
echo "record deleted; file removal unconfirmed"
```

```bash
curl -sSf -X PUT "https://epgstation.msageha.net/api/recorded/<recorded-id>/protect"
```

```bash
curl -sSf -X PUT "https://epgstation.msageha.net/api/recorded/<recorded-id>/unprotect"
```

## Add Auto-Recording Rule

Confirm with the user before adding, editing, enabling, disabling or deleting a
rule, saying which programs it affects: rules create and remove reservations.

```bash
curl -sSf -X POST "https://epgstation.msageha.net/api/rules" \
  -H "Content-Type: application/json" \
  -d '{
    "isTimeSpecification": false,
    "searchOption": {
      "keyword": "<keyword>",
      "name": true,
      "description": false,
      "extended": false,
      "GR": true,
      "BS": true,
      "CS": false,
      "SKY": false
    },
    "reserveOption": {
      "enable": true,
      "allowEndLack": true,
      "avoidDuplicate": true
    }
  }'
```

## List / Delete / Disable / Enable Rule

```bash
set -o pipefail
curl -sSf "https://epgstation.msageha.net/api/rules?offset=0&limit=20" | jq '[.rules[] | {id, keyword: .searchOption.keyword, enable: .reserveOption.enable, reservesCnt}]'
```

Deleting, disabling or enabling a rule — confirm with the user first. Each
command is a separate operation; send only the one the request asks for.

```bash
curl -sSf -X DELETE "https://epgstation.msageha.net/api/rules/<rule-id>"
```

```bash
curl -sSf -X PUT "https://epgstation.msageha.net/api/rules/<rule-id>/disable"
```

```bash
curl -sSf -X PUT "https://epgstation.msageha.net/api/rules/<rule-id>/enable"
```

## UnixtimeMS Conversion

```bash
# JST date and time to UnixtimeMS (fromdateiso8601 takes UTC, so subtract 9 h)
jq -n '(("<yyyy-mm-dd>T<hh:mm>:00Z" | fromdateiso8601) - 32400) * 1000'

# jq: UnixtimeMS to readable JST (strftime formats UTC, so add 9 h)
jq '.startAt / 1000 + 32400 | strftime("%Y-%m-%d %H:%M")'
```
