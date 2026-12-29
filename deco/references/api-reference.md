# Deco BE85 API Reference

Base URL: `https://deco-api.msageha.net/api`
FastAPI wrapper (deco-be85-api) around the TP-Link Deco BE85 (FW 1.3.0) local
APIs. `https://deco.msageha.net` is the router's own web UI (proxied to the
Deco at `172.16.1.1`), not this API. Requests to this instance don't need any
authentication header/cookie; the server logs into the router itself. The
reverse proxy admits only allowlisted LAN client IPs and rejects a request that
has an `Origin` header other than `https://deco-api.msageha.net`, `null`
included (`403`). Interactive docs:
`https://deco-api.msageha.net/docs`.

This file holds what the OpenAPI document doesn't say: how the server reaches
the router, errors, units and meanings the schemas leave out, the shape of raw
router responses, and the multi-step procedures. Read field-level schemas from
the OpenAPI document.

## Request / response schemas

`https://deco-api.msageha.net/openapi.json` (generated from the server code,
same access rules as the API; about 500 KB) has every endpoint's parameters,
request fields, enums and response models, with descriptions in Japanese. Look
up one operation instead of reading the whole document:

```bash
set -o pipefail
# List operations (the luci / app ones are in commands.md). Paths in the document
# start with /api, the Base URL's path
curl -sSf -m 30 "https://deco-api.msageha.net/openapi.json" | jq -er '.paths | to_entries[]
  | select(.key | test("^/api/(luci|app)/") | not)
  | .key as $p | .value | to_entries[] | select(.value | type == "object") | "\(.key | ascii_upcase) \($p)  \(.value.summary // "")"'

# One operation with its $refs inlined (<skill-dir>: the directory of this skill's SKILL.md)
curl -sSf -m 30 "https://deco-api.msageha.net/openapi.json" | jq -e -f "<skill-dir>/scripts/openapi-operation.jq" --arg method post --arg path /api/wireless/config
```

Most `GET` endpoints return the decrypted router response as-is (untyped in
the OpenAPI document; fields can vary by firmware). Model-backed responses
(`/devices`, `/clients`, `/network/performance`, `/network/mac-clone`,
`/wireless`, `/wireless/power`, `/device/*`, `/cloud/device-info`,
`/system/firmware`, and the `decos` items of `/dashboard`) have the
documented fields, all nullable, and keep unknown router fields. `/dashboard`
itself is an aggregate with exactly its documented fields (`internet_online`,
`deco_count`, `online_clients` and `decos` always set): a field missing there
may still be in the full router response (`/network/wan`, `/devices`, …).

Responses the document leaves untyped (besides the raw router ones):
`POST /reboot` → `{"rebooting": [<MAC>, ...]}`; `POST /wireless` →
`{"updated": {"<band>": {"<network>": {"enable": ...}}}}`; `POST /login` /
`POST /logout` → `{"logged_in": <bool>}`; `POST /system/log` →
`{"totalNum": <pages at this limit>, "currentIndex": <index>, "logList": [{"content": "..."}]}`.

Units and meanings the schemas don't state:

- `/clients` `down_speed` / `up_speed`: current traffic in kbps, not the link
  speed. `/device/speedtest` speeds are kbps too, and `-1` is a value it hasn't
  measured; `last_speed_test_time` is Unix seconds. This server also runs a
  speed test by itself once a day, so the last result need not come from one
  the user asked for.
- `/devices` `online`: the node is connected to the mesh; `null` is unknown.
  Whether the internet is reachable is `internet_online` in `/dashboard`.
- `/system/log`: pages run from the oldest line (`index` 0) to the newest (the
  last page, `totalNum` - 1). Each request takes a new snapshot, and the router
  sometimes returns one cut off before the newest lines without any sign of
  it: when lines that should be there are missing, request again. The
  timestamps are the Deco's local time. It keeps only the recent log (about an
  hour at a few hundred lines a minute).
- `cpu_usage` / `mem_usage`: 0..1 ratio.
- `/dashboard` `wan_ipv4`: a WAN address alone does not mean the internet is
  reachable; check `internet_online`.
- `/system/firmware`: a node whose `need_to_upgrade` or `software_ver` is
  `null` is unknown, not up to date.
- `/devices` `nickname` / `custom_nickname` and `/clients` `name` are decoded
  to plain text by the server; `/raw` returns them base64-encoded.
- `GET /network/wan`: `wan.dial_type` (connection type), `wan.ip_info.ip`
  (public IPv4), plus gateway / DNS fields.

## History and metrics

`GET /history` reads the Prometheus that scrapes `GET /metrics`, not the
router. Its errors are about that: `502` it failed or returned an incomplete
result, `504` it is unreachable.

`GET /metrics` (Prometheus text) queries the router several times, so it takes
a few seconds, and names each client with its MAC address. For the current
values use the typed endpoints instead.

## How the server reaches the router

Two paths, each with its own session and its own server-side lock (requests on
one path queue up):

- luci — the web UI's encrypted JSON API. Backs the typed `GET` endpoints,
  `/login`, `/logout`, `POST /system/log`, `/reboot`, `/raw` and `/luci/...`.
  Login is lazy; on 401/403, a login page or an empty `{"data": ""}` (another
  client such as the web UI took the session) it re-logs in and resends once.
- TMP — the Deco app's protocol (TLS on port 30001, SPAKE2+ login with the
  owner's TP-Link ID). Backs `POST /wireless`, `POST /wireless/config`,
  `/app/...`, and the fields of `GET /wireless` that luci lacks (Wi-Fi
  below). Connected on first use and reconnected on the next call if
  dropped. After a write the router may close the TMP port while applying
  it; requests in that window, or right after the router drops the session,
  get `504` and are not resent.

`GET /health` reports both without touching the router: `logged_in` (luci) and
`tmp_connected`; `false` just means the next call logs in.

## Errors

| Status | Meaning                                                                                                                                                              |
| ------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 400    | `confirm: false` on `POST /reboot` or a destructive `/luci/...` / `/app/...` operation; or a `Host` the server doesn't know (plain text, not JSON)                   |
| 401    | Router authentication failed (`DecoAuthError`). Once the router rejects the credentials, later calls return 401 without trying again (below)                         |
| 403    | Reverse proxy rejected the caller's IP or its `Origin` header (nginx HTML page, not JSON)                                                                            |
| 404    | `POST /reboot` without `macs` found no Deco units; guest toggle without `band` found no band; `/history` without Prometheus                                          |
| 413    | `params` (or Wi-Fi settings) don't fit in one TMP packet (about 64 KiB)                                                                                              |
| 422    | Request validation error (missing `confirm`, unknown `settings` field, invalid enum / `path`, …); `detail` says which field and why, without echoing the values sent |
| 502    | Router returned an error or an invalid response — body has `detail` and router `error_code`                                                                          |
| 504    | Router unreachable on the LAN (`DecoConnectionError`), or the TMP port is closed after a write                                                                       |

After rejected credentials, the luci path tries again on `POST /login` or a
server restart, the TMP path only on a restart. Fixing the credentials is the
user's; don't call `POST /login` repeatedly, since failed logins count against
the router's own limit.

## Wi-Fi

- `GET /wireless` `password` is a secret: select fields so it never reaches
  your output; a user who wants to see it runs the command themselves.
  `encryption_mode` / `enable_wpa3` of each band's `host` / `guest` and the
  guest's `host_isolation` come from TMP, so this read fails whenever TMP
  does (`401`, `504` …). A `null` security field means unknown, not open.
  For `mlo` TMP gives only `encryption_mode`.
- Writes (`POST /wireless`, `POST /wireless/config`) go over TMP and briefly
  disconnect clients on that band: read the band's current settings first and
  confirm with current → new (for a password, only that it changes). Name the
  bands: `network: guest` without `band` changes every non-separate band.
- Guest Wi-Fi is per band. `POST /wireless` with `network: guest` and `band`
  omitted or `null` toggles the guest on every band whose guest isn't
  `is_separate` in `/app/wireless/wlan/read` (2.4 and 5 GHz on the BE85).
  The 6 GHz guest (`is_separate: true`) is untouched even by `enable: false` —
  pass `band6` to change it. It is configured separately in the Deco app, and
  on this unit is unconfigured with `encryption_mode: owe` (no password), so
  enabling it can broadcast a passwordless guest SSID.
- In `POST /wireless/config`, `channel` / `channel_width` / `mode` apply to the
  whole band whatever `network` is. Of the guest-only values,
  `host_isolation` is in `GET /wireless`; `access_duration` and
  `bandwidth_limit` come from `POST /app/wireless/wlan/read`. `null` values
  in `settings` are dropped (they don't clear anything), so `settings` needs
  at least one non-null field. A write the router rejects changes none of its
  settings.
  Only `updated.<band>.<network>.password` is masked in the response; show
  `updated` rather than the whole body (`result` is the raw router answer).

## POST /reboot

Destructive — rebooting all units takes the whole network down for a few
minutes; rebooting one drops its clients and the mesh links behind it. Always
confirm with the user first, naming the nodes. `macs` omitted, `null` or `[]`
reboots every node — never send an empty list meaning "none".

## POST /raw

Generic passthrough to any Deco luci endpoint — not limited to the catalogue
of `/luci/...`, so it can reach forms that return credentials; print only
the fields needed. It returns the full decrypted envelope (`result` /
`error_code` or `success` / `data`) unmodified: a router-side error comes back
as HTTP `200` with `success: false` or a non-zero `error_code`; an HTTP error
or invalid response from the called endpoint is `502`. An operation named
`read` can still have side effects on forms other than those below, and other
operations can change arbitrary router settings — prefer a typed endpoint, and
confirm with the user unless the call is one of the path + operation pairs
below (for `feedback_log`, only `read`: its `build` starts work on the router). The `reboot` operation is deliberately not in
the enum.

Paths used internally by the typed endpoints (useful starting points):

| Path                                                                                                                                                | Operation    | Backs                                                         |
| --------------------------------------------------------------------------------------------------------------------------------------------------- | ------------ | ------------------------------------------------------------- |
| `admin/device?form=device_list`                                                                                                                     | read         | `/devices`                                                    |
| `admin/client?form=client_list` (`params: {"device_mac": "default"}`)                                                                               | read         | `/clients`                                                    |
| `admin/client?form=black_list`                                                                                                                      | list         | `/clients/blocked`                                            |
| `admin/network?form=wan_ipv4` / `internet` / `performance` / `mac_clone` / `wan_mode` / `dhcp_dial` / `igmp_setting` / `fast_xmit_setting` / `vlan` | read         | `/network/*`                                                  |
| `admin/network?form=lan_ip` / `ipv6` (`params: {"device_mac": "default"}`)                                                                          | read         | `/network/lan`, `/network/ipv6`                               |
| `admin/cloud?form=ddns`                                                                                                                             | get          | `/network/ddns`                                               |
| `admin/wireless?form=wlan`                                                                                                                          | read         | `GET /wireless` (writes go over TMP)                          |
| `admin/wireless?form=power` / `beamforming` / `operation_mode` / `bridge` / `ieee80211r` / `bandwidth_enhance`                                      | read         | `/wireless/*`                                                 |
| `admin/device?form=mode` / `timesetting` / `speedtest`                                                                                              | read         | `/device/*`                                                   |
| `admin/cloud_account?form=get_deviceInfo` / `check_login`                                                                                           | read         | `/cloud/device-info`, `/cloud/login-status`                   |
| `admin/web?form=extra_component_info`                                                                                                               | get          | `/system/component-info`                                      |
| `admin/component_control?form=switch_list`                                                                                                          | read         | `/system/switch-list`                                         |
| `admin/log_export?form=types`                                                                                                                       | read         | `/system/log-types`                                           |
| `admin/log_export?form=feedback_log`                                                                                                                | build → read | `/system/log` (`params: {"level"}` then `{"index", "limit"}`) |
| `admin/cloud?form=firmware_status`                                                                                                                  | check        | `/system/firmware`                                            |

## luci and Deco-app operations

`POST /luci/<module>/<form>/<operation>` calls luci
`admin/<module>?form=<form>` (`locale` has no `admin/`); `POST
/app/<controller>/<form>/<operation>` calls the TMP opcode the Deco app
uses. They cover the operations catalogued from the FW 1.3.0 image (154 luci
and 384 TMP); `/app/...` also covers features luci lacks (port forwarding,
DHCP leases, HomeShield, QoS, Wi-Fi schedules, VPN, LEDs, …). Each entry in the
OpenAPI document carries `x-deco-luci-path` or `x-deco-tmp-opcode`,
`x-deco-operation`, `x-deco-destructive` and `x-deco-read-only`. The paths in the document start with `/api`
(`/api/luci/...`); the Base URL already includes it.

- The body is `{"params": {...}}` (optional), sent to the router unvalidated:
  required fields differ per operation and firmware, and a rejected value is
  `502`. The `read` / `get` response of the same form shows the shape to write
  back. The response is the router's success body (`result` / `data`) as-is.
- Destructive operations (`x-deco-destructive: true`, 68 of them) also need
  `"confirm": true`: anything that cuts the Deco or the whole network off
  (reboot, factory reset, firmware upgrade, WAN disconnect, LAN / WAN / mesh /
  IPTV connection settings, port media, operation mode, main node, mesh
  group) or can't be undone (unbinding nodes or the cloud, admin account /
  TP-Link ID changes, clearing logs, history, reports, messages). Other writes
  — Wi-Fi, VPN, LEDs, reservations, port forwarding, blocking — run without
  `confirm`, so the server doesn't stop them: follow the confirmation rules
  in SKILL.md.
- The operation name doesn't show whether a call is side-effect free: some
  `read` / `get` / `check` operations may mark messages read or start a scan or
  test (`cloud/message/read`, `acs_optimize/read`, `internet_test/get`). A
  call the user didn't ask for runs without asking only when its entry has
  `x-deco-read-only: true`; otherwise confirm first.
- Use `POST /wireless` / `POST /wireless/config` (or
  `/app/wireless/wlan/write`) for Wi-Fi writes: luci's
  `/luci/wireless/wlan/write` fails guest writes with HTTP 500.
- OpenVPN profile insert/update (`/app/vpn_client/server/{insert,update}`)
  needs a config file already uploaded to the router; this API can't upload
  files, so set OpenVPN up in the Deco app.
- Responses return what the router stores, including Wi-Fi / PPPoE / VPN
  passwords and WireGuard keys — select only the fields needed so they never
  reach your output.
- Not exposed: pre-login steps, mesh node-to-node calls, debug opcodes,
  multipart / file transfer forms (config backup / restore, firmware
  upload), and reads that return the admin password or cloud tokens.

Writes the router handles in ways their names don't show:

- `/app/wireless/mlo_network/write`: send `{"params": {"mlo": {…}}}` with every
  field of the `mlo` that `/app/wireless/mlo_network/read` returns, except
  `band_list`, and only the wanted ones changed. With some of them missing it
  answers success but turns MLO off.
- `/app/wireless/wifi_schedule/write` is always rejected, whatever the params:
  point the user to the Deco app for the Wi-Fi schedule.
- `/app/cloud/auto_upgrade/write`: `time_begin` / `time_end` are read as
  strings but must be written as numbers.

Operations used for common tasks:

| Task                     | Steps                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| ------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Run a speed test         | `POST /device/speedtest` (no body), then poll `GET /device/speedtest` every few seconds until `status` is `idle` and `last_speed_test_time` is a new number (`fail` = failed; about 1 min; fields can be `null` mid-test). Speeds are kbps                                                                                                                                                                                                               |
| Firmware upgrade         | `GET /system/firmware` (stop unless a node has `need_to_upgrade`) → `POST /luci/cloud/firmware/download` `{}` → poll `POST /luci/cloud/firmware_status/read` until `download_progress` is 100 (a poll whose `status` is `fail`, `preparing` or missing doesn't count) → `POST /luci/cloud/firmware_status/upgrade` `{"confirm": true}`. What each step's result means and when not to resend: the Firmware Upgrade section of [commands.md](commands.md) |
| LEDs                     | `POST /app/device/led/read` `{}` → `{enable, enable_night_mode, time_begin, time_end, …}`; `POST /app/device/led/write` `{"params": {"enable": <bool>, "enable_night_mode": <bool>}}`: to turn them off send both as `false`, since `enable: false` alone leaves the night schedule on; to turn them on keep `enable_night_mode` as read unless the user wants it changed. `time_begin` / `time_end` are numbers, minutes from midnight                  |
| Guest-only Wi-Fi details | `POST /app/wireless/wlan/read` `{}` (per band: `guest.is_separate`, `host_isolation`, `access_duration`, `bandwidth_limit`; also passwords)                                                                                                                                                                                                                                                                                                              |
| DHCP reservations        | `POST /luci/client/addr_reservation/getlist` `{}` (`add` / `modify` / `remove` to change). The reservations are synced from the device inventory (local-home-services), and the next successful sync undoes changes made here that differ from it: change the inventory instead (SKILL.md)                                                                                                                                                               |
| Port forwarding          | `POST /app/nat/vs/getlist` `{}` (`add` / `modify` / `remove` to change; `add` takes `protocol` and `service_type` in lower case, e.g. `tcp` and `custom`, and returns the `port_forwarding_id` that `remove` needs)                                                                                                                                                                                                                                      |
| Block / unblock a client | `POST /luci/client/black_list/{block,unblock}` (list: `GET /clients/blocked`)                                                                                                                                                                                                                                                                                                                                                                            |
