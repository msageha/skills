# Daikin MCK706A Command Recipes

Ready-to-run `curl` examples for common tasks. For other endpoints and for
request/response schemas, see [api-reference.md](api-reference.md): how to look
them up in the server's OpenAPI document, and what the document leaves out. Base URL: `https://daikin.msageha.net/api`.
Run requests sequentially — the server serializes them behind one unit session.

The examples call curl with `-sSf` under `set -o pipefail`, as SKILL.md
requires. Free text taken from responses, web pages or other external sources
(names, descriptions, URLs) goes into the body through a file, not pasted into
the command: `jq -n --rawfile v "<text-file>" '($v | sub("\r?\n$"; "")) as $v | <filter>' > "<body-file>"`
builds the body (dropping the file's trailing LF or CRLF), and
`--data-binary @"<body-file>"` sends it. Build a body whose value holds a quote
or backslash with jq too, since it breaks a JSON literal in `-d '…'`: pass the
value with `--arg <name> '<value>'`. A value holding a `'` would end that shell
quote, so write it to a file with your file-writing tool, not a shell command,
and read it as above.

## Health

```bash
set -o pipefail
curl -sSf "https://daikin.msageha.net/api/health" | jq .
```

## Air / Operation Status

```bash
set -o pipefail
curl -sSf "https://daikin.msageha.net/api/status" | jq .

# Just the room environment
curl -sSf "https://daikin.msageha.net/api/status" | jq '{
  power, temperature_c, humidity_pct
}'

# Air-quality levels (0 = clean .. 5) and raw sensor values (unit unknown — relative only)
curl -sSf "https://daikin.msageha.net/api/status" | jq '{
  pm25_level, dust_level, odor_level, pm25_raw, dust_raw, odor_raw
}'

# Current operation settings
curl -sSf "https://daikin.msageha.net/api/status" | jq '{
  power, humidify, course, fan_speed, humidity_setting
}'

# When /status answers 502: the detail names the property it can't decode
# (--fail-with-body keeps the error body that -f drops)
curl -sS --fail-with-body "https://daikin.msageha.net/api/status" | jq '{detail, rsc}'

# Value stored in every write target (per side / per course)
curl -sSf "https://daikin.msageha.net/api/status" | jq -e '.settings'

# Values each write target accepts (per side / per course)
curl -sSf "https://daikin.msageha.net/api/status" | jq -e '.choices'

# Maintenance signs
curl -sSf "https://daikin.msageha.net/api/status" | jq '{
  water_supply_sign, filter_drying, deodorizing_filter_off_sign,
  streamer_maintenance_sign, error_code
}'
```

## History

```bash
set -o pipefail
# range: 6h, 24h (default), 7d, 30d. Each series is a list of {time (UTC), value (the average of the
# 5 minutes up to it, or of the step when that is longer)}. missing is how many of the range's
# points have no record: when it isn't 0, say so when reporting
curl -sSf "https://daikin.msageha.net/api/history?range=24h" \
  | jq 'def t: sub("\\.[0-9]+"; "") | fromdate;
      (((.end | t) - (.start | t)) / .step_seconds + 1) as $all
      | {start, end, step_seconds} + (to_entries | map(select(.value | type == "array")
      | .value |= if length == 0 then "no record" else
        {points: length, missing: ($all - length), min: (min_by(.value) | {value, time}), avg: (map(.value) | add / length),
         max: (max_by(.value) | {value, time}), last: last.value} end) | from_entries)'
```

## Power ON/OFF (purpose-built; when asked, no further confirmation)

```bash
set -o pipefail
# Turn on
curl -sSf -X POST "https://daikin.msageha.net/api/power" \
  -H "Content-Type: application/json" \
  -d '{"on": true}' | jq .

# Turn off
curl -sSf -X POST "https://daikin.msageha.net/api/power" \
  -H "Content-Type: application/json" \
  -d '{"on": false}' | jq .
```

## Humidify + purify / purify only (purpose-built; when asked, no further confirmation)

```bash
set -o pipefail
# Humidify + purify
curl -sSf -X POST "https://daikin.msageha.net/api/humidify" \
  -H "Content-Type: application/json" \
  -d '{"on": true}' | jq .

# Purify only
curl -sSf -X POST "https://daikin.msageha.net/api/humidify" \
  -H "Content-Type: application/json" \
  -d '{"on": false}' | jq .
```

## Course (purpose-built; when asked, no further confirmation)

Values: `choices.courses.<side>` in `GET /status`, for the side named in
`humidify`, chosen as SKILL.md describes. A course not listed there returns
409 without writing anything.

```bash
set -o pipefail
# Pollen course on the purify side (/status.humidify was false)
curl -sSf -X POST "https://daikin.msageha.net/api/course" \
  -H "Content-Type: application/json" \
  -d '{"course": "pollen", "humidify": false}' | jq . &&
  # Read back the written target, only after the write succeeded
  curl -sSf "https://daikin.msageha.net/api/status" | jq -e '.settings.courses.purify == "pollen"'
```

## Fan Speed (purpose-built; when asked, no further confirmation)

Values: `choices.fan_speeds.<side>` in `GET /status`, for the side named in
`humidify`. Only affects the airflow while `course` is `manual`.

```bash
set -o pipefail
# Turbo on the purify side (/status.humidify was false)
curl -sSf -X POST "https://daikin.msageha.net/api/fan-speed" \
  -H "Content-Type: application/json" \
  -d '{"fan_speed": "turbo", "humidify": false}' | jq . &&
  # Read back the written target, only after the write succeeded
  curl -sSf "https://daikin.msageha.net/api/status" | jq -e '.settings.fan_speeds.purify == "turbo"'
```

## Humidity Setting (purpose-built; when asked, no further confirmation)

Values: `choices.humidity_settings.<course>` in `GET /status`, for the course
named in `course`, chosen as SKILL.md describes. A course missing there has
no humidity setting (409).

```bash
set -o pipefail
# Standard for the auto_fan course
curl -sSf -X POST "https://daikin.msageha.net/api/humidity-setting" \
  -H "Content-Type: application/json" \
  -d '{"humidity_setting": "standard", "course": "auto_fan"}' | jq . &&
  # Read back the written target, only after the write succeeded
  curl -sSf "https://daikin.msageha.net/api/status" | jq -e '.settings.humidity_settings.auto_fan == "standard"'
```

## Device Info

```bash
set -o pipefail
curl -sSf "https://daikin.msageha.net/api/info" | jq .

# Connected Wi-Fi (wlan_ssid, not ssid — that one is the adapter's setup AP)
curl -sSf "https://daikin.msageha.net/api/info" | jq '{name, firmware, wlan_ssid, wlan_rssi_dbm}'
```

## Full Property Tree (sensor exploration)

```bash
set -o pipefail
curl -sSf "https://daikin.msageha.net/api/tree" | jq .

# Watch which properties change over time (identify unmapped sensors)
d=$(mktemp -d) || exit 1; trap 'rm -f "$d"/tree1.json "$d"/tree2.json; rmdir "$d"' EXIT
curl -sSf "https://daikin.msageha.net/api/tree" | jq 'with_entries(.value = .value.value)' > "$d/tree1.json" || exit 1
sleep 30
curl -sSf "https://daikin.msageha.net/api/tree" | jq 'with_entries(.value = .value.value)' > "$d/tree2.json" || exit 1
diff <(jq -S . "$d/tree1.json") <(jq -S . "$d/tree2.json")
```

## Raw dsiot Read (safe)

```bash
set -o pipefail
curl -sSf -X POST "https://daikin.msageha.net/api/read" \
  -H "Content-Type: application/json" \
  -d '{"targets": ["/dsiot/edge/adr_0100.dgc_status", "/dsiot/edge.adp_i"]}' | jq .

# List every address the unit exposes
curl -sSf -X POST "https://daikin.msageha.net/api/read" \
  -H "Content-Type: application/json" \
  -d '{"targets": ["/dsiot/edge"]}' | jq .
```

## Raw dsiot Write (destructive — confirm with the user first)

Prefer `/power`, `/humidify`, `/course`, `/fan-speed`, `/humidity-setting`
when they cover the need. Before writing, follow the POST /write section of
api-reference: read the property and note its `pv`, write only a supported
value, and read the `pv` back.

```bash
set -o pipefail
# Before: note the current value; stop if the property can't be read
curl -sSf "https://daikin.msageha.net/api/tree" | jq -e '."e_1002/e_A002/p_01".pv | strings' \
  || { echo "property not found"; exit 1; }

# Equivalent of power off via raw write, then read back and compare with the value sent
code=$(curl -sS -o /dev/null -w '%{http_code}' -X POST "https://daikin.msageha.net/api/write" \
  -H "Content-Type: application/json" \
  -d '{"to": "/dsiot/edge/adr_0100.dgc_status",
       "entity_path": ["e_1002", "e_A002", "p_01"],
       "pv": "00", "confirm": true}') && [ "$code" = 200 ] \
  || { echo "write failed (HTTP ${code:-none}) — re-read the property before retrying"; exit 1; }
curl -sSf "https://daikin.msageha.net/api/tree" | jq -e '."e_1002/e_A002/p_01".pv == "00"' >/dev/null \
  || { echo "read-back doesn't show the new value"; exit 1; }
```
