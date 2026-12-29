# Deco BE85 Command Recipes

Ready-to-run `curl` examples for common tasks. For other endpoints and for
request/response schemas, see [api-reference.md](api-reference.md): how to look
them up in the server's OpenAPI document, and what the document leaves out. Base URL: `https://deco-api.msageha.net/api`
(`deco.msageha.net` without `-api` is the router's web UI).
Run requests sequentially — the server serializes them per router session.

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

## Health / Dashboard

```bash
set -o pipefail
curl -sSf "https://deco-api.msageha.net/api/health" | jq .

# Login is lazy; force it (or drop the router session) explicitly
curl -sSf -X POST "https://deco-api.msageha.net/api/login" | jq .
curl -sSf -X POST "https://deco-api.msageha.net/api/logout" | jq .

curl -sSf "https://deco-api.msageha.net/api/dashboard" | jq '{
  internet_online, wan_ipv4, connection_type,
  cpu_usage, mem_usage, deco_count, online_clients
}'
```

## Deco Units (Mesh Nodes)

```bash
set -o pipefail
curl -sSf "https://deco-api.msageha.net/api/devices" | jq '.[] | {
  nickname, role, device_ip, mac, online, software_ver
}'
```

## Connected Clients

```bash
set -o pipefail
# Online clients only
curl -sSf "https://deco-api.msageha.net/api/clients?online_only=true" | jq '.[] | {
  name, ip, mac, connection_type, down_speed, up_speed
}'

# Blocked clients
curl -sSf "https://deco-api.msageha.net/api/clients/blocked" | jq '.[] | {name, mac}'
```

## Wi-Fi Status

```bash
set -o pipefail
# Enable state per band (host / guest)
curl -sSf "https://deco-api.msageha.net/api/wireless" | jq 'to_entries
  | map(select((.key | startswith("band")) and (.value | type == "object")))
  | map({band: .key, host: .value.host.enable, guest: .value.guest.enable})'

# SSID and security (select fields; never print .password)
curl -sSf "https://deco-api.msageha.net/api/wireless" \
  | jq '.band5_1.host | {ssid, encryption_mode, enable_wpa3}'

# Radio details
curl -sSf "https://deco-api.msageha.net/api/wireless/power" | jq .
curl -sSf "https://deco-api.msageha.net/api/wireless/beamforming" | jq .
curl -sSf "https://deco-api.msageha.net/api/wireless/operation-mode" | jq .
curl -sSf "https://deco-api.msageha.net/api/wireless/bridge" | jq .
curl -sSf "https://deco-api.msageha.net/api/wireless/roaming" | jq .
curl -sSf "https://deco-api.msageha.net/api/wireless/bandwidth" | jq .
```

## Wi-Fi ON/OFF (band toggle)

Briefly disconnects clients on that band: read the current state with
`GET /wireless` and confirm with current → new first, naming the bands.

```bash
set -o pipefail
# Turn guest Wi-Fi OFF (2.4 + 5 GHz together; the separate 6 GHz guest is untouched)
curl -sSf -X POST "https://deco-api.msageha.net/api/wireless" \
  -H "Content-Type: application/json" \
  -d '{"network": "guest", "enable": false}' | jq .

# The 6 GHz guest is separate: enabling it ({"band": "band6", "network": "guest", "enable": true})
# broadcasts a guest SSID with no password (OWE) — confirm it with the user first.

# Turn 6 GHz host Wi-Fi OFF
curl -sSf -X POST "https://deco-api.msageha.net/api/wireless" \
  -H "Content-Type: application/json" \
  -d '{"band": "band6", "network": "host", "enable": false}' | jq .
```

## Wi-Fi Config (SSID / password / channel)

Briefly disconnects clients: read the band's current settings and confirm with
current → new first (for the password, only that it changes). `ssid` / `password` in plain text.
Only `updated` has the password masked, so print that rather than the whole
response. Neither value goes into the command: the user writes the new
password to a file outside the repository (`<password-file>`), you write the
new SSID to another file (`<ssid-file>`) without passing it through the shell,
and jq reads both, builds the body into a temporary file (a trailing LF or
CRLF is dropped, and the JSON stays valid whatever characters the values
contain), and curl sends that file only when jq succeeded. Check the status,
then compare the stored SSID and password with the files without printing the
password; afterwards delete `<ssid-file>` and ask the user to delete
`<password-file>`.

```bash
set -o pipefail
# Change a guest's SSID and password (mktemp files are readable only by you). Guest Wi-Fi
# is per band: run this for each of band2_4 / band5_1 the request covers. To change only
# one of the two values, leave the other out of the settings and of the comparison
band=band5_1
body=$(mktemp) && resp=$(mktemp) || exit 1; trap 'rm -f "$body" "$resp"' EXIT
jq -n --arg band "$band" --rawfile ssid "<ssid-file>" --rawfile pw "<password-file>" \
  '($ssid | sub("\r?\n$"; "")) as $ssid | ($pw | sub("\r?\n$"; "")) as $pw
   | if ($ssid == "" or $pw == "") then error("SSID or password is empty") else
     {band: $band, network: "guest", settings: {ssid: $ssid, password: $pw}} end' \
  > "$body" || exit 1
code=$(curl -sS -o "$resp" -w '%{http_code}' -X POST "https://deco-api.msageha.net/api/wireless/config" \
  -H "Content-Type: application/json" --data-binary @"$body") && [ "$code" = 200 ] \
  || { echo "failed (HTTP ${code:-none})"; jq '{error_code} // empty' "$resp" 2>/dev/null; exit 1; }
jq .updated "$resp"
# Read back: true / false only, neither password is printed
curl -sSf "https://deco-api.msageha.net/api/wireless" \
  | jq -e --arg band "$band" --rawfile ssid "<ssid-file>" --rawfile pw "<password-file>" \
    '.[$band].guest.ssid == ($ssid | sub("\r?\n$"; ""))
     and .[$band].guest.password == ($pw | sub("\r?\n$"; ""))'
```

The 6 GHz guest uses OWE and has no password, so a password change doesn't
cover it. To change its SSID, send and read back only that:

```bash
set -o pipefail
body=$(mktemp) || exit 1; trap 'rm -f "$body"' EXIT
jq -n --rawfile ssid "<ssid-file>" '($ssid | sub("\r?\n$"; "")) as $ssid
  | if $ssid == "" then error("SSID is empty") else {band: "band6", network: "guest", settings: {ssid: $ssid}} end' \
  > "$body" || exit 1
curl -sSf -X POST "https://deco-api.msageha.net/api/wireless/config" \
  -H "Content-Type: application/json" --data-binary @"$body" | jq .updated || exit 1
curl -sSf "https://deco-api.msageha.net/api/wireless" \
  | jq -e --rawfile ssid "<ssid-file>" '.band6.guest.ssid == ($ssid | sub("\r?\n$"; ""))'
```

Guest-only limits (`access_duration`, `bandwidth_limit`) are read back with
`POST /app/wireless/wlan/read` (Other Router Operations below), not
`GET /wireless`.

```bash
set -o pipefail
# Guest limits (guest only): no time limit, isolate guests from the main network
curl -sSf -X POST "https://deco-api.msageha.net/api/wireless/config" \
  -H "Content-Type: application/json" \
  -d '{"band": "band5_1", "network": "guest",
       "settings": {"access_duration": -1, "host_isolation": true}}' | jq .updated

# Limit guest bandwidth (kbps, 1 Mbps = 1024 as in the Deco app). All three fields are needed:
# take the ones you don't change from the band's current bandwidth_limit, as numbers
curl -sSf -X POST "https://deco-api.msageha.net/api/wireless/config" \
  -H "Content-Type: application/json" \
  -d '{"band": "band5_1", "network": "guest", "settings": {"bandwidth_limit":
       {"enable": true, "downstream_bandwidth": 51200, "upstream_bandwidth": 20480}}}' | jq .updated

# Fix the 5 GHz channel (radio setting — applies to the whole band)
curl -sSf -X POST "https://deco-api.msageha.net/api/wireless/config" \
  -H "Content-Type: application/json" \
  -d '{"band": "band5_1", "settings": {"channel": 36}}' | jq .updated
```

## Network Status

```bash
set -o pipefail
curl -sSf "https://deco-api.msageha.net/api/network/wan" | jq '.wan | {dial_type, ip: .ip_info.ip}'
curl -sSf "https://deco-api.msageha.net/api/network/internet" | jq .
curl -sSf "https://deco-api.msageha.net/api/network/lan" | jq .
curl -sSf "https://deco-api.msageha.net/api/network/ipv6" | jq .
curl -sSf "https://deco-api.msageha.net/api/network/performance" | jq .

# WAN details
curl -sSf "https://deco-api.msageha.net/api/network/wan-mode" | jq .
curl -sSf "https://deco-api.msageha.net/api/network/dhcp-dial" | jq .
curl -sSf "https://deco-api.msageha.net/api/network/igmp" | jq .
curl -sSf "https://deco-api.msageha.net/api/network/fast-xmit" | jq .
curl -sSf "https://deco-api.msageha.net/api/network/vlan" | jq .
curl -sSf "https://deco-api.msageha.net/api/network/ddns" | jq .
curl -sSf "https://deco-api.msageha.net/api/network/mac-clone" | jq .
```

## History

```bash
set -o pipefail
# range: 6h, 24h (default), 7d, 30d. Each series is a list of {time (UTC), value (the average of the
# 5 minutes up to it, or of the step when that is longer)}. missing is how many of the range's
# points have no record: when it isn't 0, say so when reporting
curl -sSf "https://deco-api.msageha.net/api/history?range=24h" \
  | jq 'def t: sub("\\.[0-9]+"; "") | fromdate;
      (((.end | t) - (.start | t)) / .step_seconds + 1) as $all
      | {start, end, step_seconds} + (to_entries | map(select(.value | type == "array")
      | .value |= if length == 0 then "no record" else
        {points: length, missing: ($all - length), min: (min_by(.value) | {value, time}), avg: (map(.value) | add / length),
         max: (max_by(.value) | {value, time}), last: last.value} end) | from_entries)'

# When the internet was down: a point below 1 means it was down at some moment of the
# window that ends at its time (28 min at 7d; a shorter range tells the time more closely)
curl -sSf "https://deco-api.msageha.net/api/history?range=7d" \
  | jq 'def t: sub("\\.[0-9]+"; "") | fromdate;
      (((.end | t) - (.start | t)) / .step_seconds + 1) as $all
      | .internet_online as $p | if $p == [] then "no record" else {start, end, step_seconds,
        points: ($p | length), missing: ($all - ($p | length)), down: [$p[] | select(.value < 1)]} end'
```

## Device / Cloud Info

```bash
set -o pipefail
curl -sSf "https://deco-api.msageha.net/api/device/mode" | jq .
curl -sSf "https://deco-api.msageha.net/api/device/time" | jq .
curl -sSf "https://deco-api.msageha.net/api/device/speedtest" | jq .   # last result only (kbps), doesn't run a test
curl -sSf "https://deco-api.msageha.net/api/cloud/device-info" | jq .
curl -sSf "https://deco-api.msageha.net/api/cloud/login-status" | jq .
```

## System Log / Firmware

```bash
set -o pipefail
# Log categories (value = level below)
curl -sSf "https://deco-api.msageha.net/api/system/log-types" | jq .

# Newest entries up to level 3 (ERROR). Pages start at the oldest line, so get the
# number of pages first, then read the last one (lower the index for older lines)
last=$(curl -sSf -X POST "https://deco-api.msageha.net/api/system/log" \
  -H "Content-Type: application/json" -d '{"level": 3, "index": 0, "limit": 50}' \
  | jq -e '[.totalNum - 1, 0] | max') || exit 1
curl -sSf -X POST "https://deco-api.msageha.net/api/system/log" \
  -H "Content-Type: application/json" -d "{\"level\": 3, \"index\": $last, \"limit\": 50}" \
  | jq '{totalNum, currentIndex, lines: [.logList[].content]}'

# Firmware update check per node (asks TP-Link cloud; takes a few seconds)
curl -sSf "https://deco-api.msageha.net/api/system/firmware" | jq '.[] | {
  device_model, software_ver, new_version, need_to_upgrade
}'

# Component info / UI switches
curl -sSf "https://deco-api.msageha.net/api/system/component-info" | jq .
curl -sSf "https://deco-api.msageha.net/api/system/switch-list" | jq .
```

## Speed Test

```bash
set -o pipefail
base=https://deco-api.msageha.net/api
before=$(curl -sSf -m 10 "$base/device/speedtest" | jq -e '.last_speed_test_time | numbers // "none"') \
  || { echo "cannot read the last result"; exit 1; }
# A 4xx means it didn't start; after a 5xx or timeout it may have, so keep polling
code=$(curl -sS -m 30 -o /dev/null -w '%{http_code}' -X POST "$base/device/speedtest") || true
case "$code" in 4*) echo "start rejected (HTTP $code)"; exit 1 ;; esac
# About 1 min; give up after 5 min or on status "fail"
r=$(mktemp) || exit 1; trap 'rm -f "$r"' EXIT
deadline=$((SECONDS + 300))
while sleep 5; [ "$SECONDS" -lt "$deadline" ]; do
  curl -sSf -m 10 -o "$r" "$base/device/speedtest" || continue
  [ "$(jq -r '.status' "$r")" = fail ] && { echo "speed test failed"; exit 1; }
  jq -e --argjson before "$before" '.status == "idle" and .ever_tested
      and (.last_speed_test_time | type == "number") and .last_speed_test_time != $before
      and (.down_speed | type == "number") and (.up_speed | type == "number")' "$r" >/dev/null \
    && { jq 'def mbps: if . < 0 then "not measured" else . / 1000 end;
      {down_mbps: (.down_speed | mbps), up_mbps: (.up_speed | mbps)}' "$r"; exit 0; }
done
echo "no new result within 5 min (last response: $(cat "$r"))"; exit 1
```

## LEDs

```bash
set -o pipefail
curl -sSf -X POST "https://deco-api.msageha.net/api/app/device/led/read" \
  -H "Content-Type: application/json" -d '{}' | jq .

# Turn the LEDs off, the night schedule included (confirm first unless the user asked for it)
curl -sSf -X POST "https://deco-api.msageha.net/api/app/device/led/write" \
  -H "Content-Type: application/json" -d '{"params": {"enable": false, "enable_night_mode": false}}' | jq .
```

## Firmware Upgrade (destructive — network down for minutes; confirm first)

Run each step separately and go on only when the previous one succeeded (or, for
step 2, may have started — step 3 then tells).

1. Check — don't skip it: the router reports download progress only after a
   check in the same router session. Stop unless some node has
   `need_to_upgrade: true` (`null` means unknown):

```bash
set -o pipefail
curl -sSf "https://deco-api.msageha.net/api/system/firmware" | jq '.[] | {mac, device_model, software_ver, new_version, need_to_upgrade}'
```

2. Download. `200` with curl exit 0 means it started; a `4xx` means it didn't —
   stop. On anything else (a `5xx`, timeout, dropped connection `000`) it may
   have started: don't resend, and let step 3 tell:

```bash
code=$(curl -sS -m 30 -o /dev/null -w '%{http_code}' -X POST "https://deco-api.msageha.net/api/luci/cloud/firmware/download" \
  -H "Content-Type: application/json" -d '{}') && rc=0 || rc=$?
case "$rc:$code" in
  0:200) echo "download started" ;;
  *:4*) echo "download not started (HTTP $code)"; exit 1 ;;
  *) echo "download may have started (curl exit $rc, HTTP $code): go on to step 3 without resending"; exit 2 ;;
esac
```

3. Poll until the download completes. Check `status` before
   `download_progress`: 5 consecutive polls with `status` `fail`, `preparing`
   or missing mean it failed (their progress doesn't count). If step 2 didn't return `200`, this also
   tells whether the download started:

```bash
r=$(mktemp) || exit 1; trap 'rm -f "$r"' EXIT
deadline=$((SECONDS + 600)); misses=0
while sleep 3; [ "$SECONDS" -lt "$deadline" ]; do
  curl -sSf -m 30 -o "$r" -X POST "https://deco-api.msageha.net/api/luci/cloud/firmware_status/read" \
    -H "Content-Type: application/json" -d '{}' || { echo "read failed; download state unknown — don't resend step 2"; exit 1; }
  case "$(jq -r '.status' "$r")" in
    fail | preparing | null | "") misses=$((misses + 1)); [ "$misses" -ge 5 ] && { echo "download failed"; exit 1; }; continue ;;
  esac
  misses=0
  jq -c '{status, download_progress}' "$r"
  jq -e '.download_progress == 100' "$r" >/dev/null && { echo "downloaded"; exit 0; }
done
echo "not downloaded within 10 min"; exit 1
```

4. Upgrade (`upgrade_time` + `reboot_time` = expected downtime in seconds). A
   4xx means it didn't start. On a 5xx, timeout, dropped connection or
   unparsable response, the upgrade may have started — don't resend. A `200`
   only means the router accepted it: in every case, wait several minutes and
   report the upgrade as done only when each node's `software_ver` (by `mac`)
   in step 1 shows the new version:

```bash
set -o pipefail
curl -sSf -m 120 -X POST "https://deco-api.msageha.net/api/luci/cloud/firmware_status/upgrade" \
  -H "Content-Type: application/json" -d '{"confirm": true}' | jq -e 'if (.upgrade_time | type) == "number" and (.reboot_time | type) == "number"
    then {upgrade_time, reboot_time} else error("no upgrade_time / reboot_time in the response") end'
```

## Other Router Operations (`/luci/...`, `/app/...`)

A call the user didn't ask for runs without asking only when the list below
shows `x-deco-read-only` as `true` (the reads in this section are); a name such
as `read` or `get` doesn't prove the call has no side effects. Calls the user
asked for follow the confirmation rules in SKILL.md. Responses can include passwords and keys (sometimes base64) — print only the
fields needed.

```bash
set -o pipefail
# List operations (path, read-only flag, destructive flag); replace <keyword>, e.g. speedtest
curl -sSf "https://deco-api.msageha.net/openapi.json" | jq -r '.paths | to_entries[]
  | select(.key | test("^/api/(luci|app)/")) | select(.key | test("<keyword>"))
  | "\(.key)\t\(.value.post["x-deco-read-only"])\t\(.value.post["x-deco-destructive"])"'

# DHCP reservations (to change one, edit the device inventory instead: SKILL.md)
curl -sSf -X POST "https://deco-api.msageha.net/api/luci/client/addr_reservation/getlist" \
  -H "Content-Type: application/json" -d '{}' | jq .

# Port forwarding rules
curl -sSf -X POST "https://deco-api.msageha.net/api/app/nat/vs/getlist" \
  -H "Content-Type: application/json" -d '{}' | jq .

# Guest-only Wi-Fi details (response also holds passwords — show only these fields)
curl -sSf -X POST "https://deco-api.msageha.net/api/app/wireless/wlan/read" \
  -H "Content-Type: application/json" -d '{}' \
  | jq 'with_entries(select((.key | startswith("band")) and (.value.guest | type == "object")))
        | map_values(.guest | {enable, is_separate, encryption_mode, host_isolation, access_duration, bandwidth_limit})'
```

## Reboot (destructive — confirm with the user first)

```bash
set -o pipefail
# All Deco units
curl -sSf -X POST "https://deco-api.msageha.net/api/reboot" \
  -H "Content-Type: application/json" \
  -d '{"confirm": true}' | jq .

# Specific units (MACs from GET /devices) — drops their clients and the mesh links
# behind them. An empty or null "macs" reboots every unit, so stop if the lookup
# found nothing
curl -sSf -X POST "https://deco-api.msageha.net/api/reboot" \
  -H "Content-Type: application/json" \
  -d '{"confirm": true, "macs": ["<mac>"]}' | jq .
```

## Raw Passthrough (advanced)

A path + operation pair from api-reference's table of paths the typed
endpoints use (for `feedback_log`, only `read`) is safe; for any other call, confirm first — even a `read` can
have side effects. `/raw` reaches any form, including ones that return credentials — print only
the fields needed.

```bash
set -o pipefail
curl -sSf -X POST "https://deco-api.msageha.net/api/raw" \
  -H "Content-Type: application/json" \
  -d '{"path": "admin/client?form=client_list", "operation": "read",
       "params": {"device_mac": "default"}}' \
  | jq 'if .success == false or ((.error_code // 0) != 0) then {success, error_code}
        else (.result // .data).client_list | map({name: (.name // "" | @base64d), ip, mac}) end'
```

A router-side error comes back as HTTP 200 with `success: false` or a
non-zero `error_code` in the envelope. `/raw` returns names base64-encoded
(the typed `GET /clients` decodes them).
