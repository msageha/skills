# Daikin MCK706A API Reference

Base URL: `https://daikin.msageha.net/api`
FastAPI wrapper (daikin-mck706a-api) around the Daikin MCK706A-W air purifier's
local `dsiot` API (`POST /dsiot/multireq` on the unit). Requests to this
instance don't need any authentication header/cookie; the reverse proxy admits
only allowlisted LAN client IPs and rejects a request that has an `Origin`
header other than `https://daikin.msageha.net`, `null` included (`403`).
Interactive docs:
`https://daikin.msageha.net/docs`.

This file holds what the OpenAPI document doesn't say: errors, how to find
the values the unit accepts, how the two operation sides interact, and the raw
dsiot layer. Read field-level schemas from the OpenAPI document.

## Request / response schemas

`https://daikin.msageha.net/openapi.json` (generated from the server code, same
access rules as the API) has every endpoint's fields, types, required flags,
enums and response models, with field descriptions in Japanese. Look up one
operation instead of reading the whole document:

```bash
set -o pipefail
# List operations. Paths in the document start with /api, the Base URL's path
curl -sSf -m 30 "https://daikin.msageha.net/openapi.json" | jq -er '.paths | to_entries[]
  | .key as $p | .value | to_entries[] | select(.value | type == "object") | "\(.key | ascii_upcase) \($p)  \(.value.summary // "")"'

# One operation with its $refs inlined (<skill-dir>: the directory of this skill's SKILL.md)
curl -sSf -m 30 "https://daikin.msageha.net/openapi.json" | jq -e -f "<skill-dir>/scripts/openapi-operation.jq" --arg method get --arg path /api/status
```

A `/status` or `/info` field is `null` when the unit didn't return the value;
`course` / `fan_speed` are also `null` while `humidify` is, since the side is
unknown. A value in `/status.settings` is also `null` when the server can't
decode it; an undecodable value that the top-level `course` / `fan_speed` /
`humidity_setting` need (the current side's course and fan speed, the
humidify-side course and its humidity setting) makes `/status` answer `502`
instead.

## Errors

The OpenAPI document lists only `200` / `422` (and `404` on `/history`); the
server also returns:

| Status | Meaning                                                                                                                                                                                                                           |
| ------ | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| 403    | Reverse proxy rejected the caller's IP or its `Origin` header (nginx HTML page, not JSON)                                                                                                                                         |
| 409    | Value the unit doesn't accept: for `/course`, `/fan-speed` and `/humidity-setting`, not in the write target's `choices` in `/status`; for `/humidify`, a changeover the unit lacks (`DaikinUnsupportedError`); nothing is written |
| 422    | Request validation error (missing or `false` `confirm`, invalid dsiot address/hex, unknown enum value, unknown field in the body)                                                                                                 |
| 502    | Unit returned an error or a value the server can't decode — body has `detail` and dsiot `rsc` (`null` unless the unit sent one; `200x` = success, `2004` on successful writes; `4000` bad parameter, `4041` no such address)      |
| 504    | Unit unreachable on the LAN (`DaikinConnectionError`)                                                                                                                                                                             |

Requests are serialized behind a server-side lock; concurrent calls queue up.

The control endpoints echo the value set (`{"power": true}`,
`{"humidify": false}`, `{"course": "pollen"}`, `{"fan_speed": "turbo"}`,
`{"humidity_setting": "standard"}`); a 200 means the unit accepted the write.
`GET /health` returns `{"status": "ok", "host": <unit URL>}` without touching
the unit.

## History

`GET /history` reads the Prometheus that scrapes `GET /metrics`, not the unit:
`502` means that it failed or returned an incomplete result, `504` that it is
unreachable.

## Values the unit accepts

The OpenAPI enums list every value the dsiot protocol defines (in wire order,
0-based); the unit accepts only part of them, and `choices` in `GET /status`
lists that part per write target. The lists come from the bitmask the unit
advertises for each property (`md.mx`), which the server also checks before
writing:

| `choices` for the target                | Write                                           |
| --------------------------------------- | ----------------------------------------------- |
| value listed                            | Sent to the unit (`502` if the unit rejects it) |
| value not listed                        | `409`, nothing written                          |
| course missing from `humidity_settings` | `409` (the course has no humidity setting)      |
| `null` (mask missing or unreadable)     | `502`, nothing written; don't write it          |

`POST /humidify` returns `409` if the unit can't humidify.

Semantics come from the official DAIKIN Smart App's air-purifier definitions
and were checked on the real unit (FW `3_15_0`, `api_ver 2_2`): `power`,
`humidify`, `course`, `fan_speed`, `humidity_setting` by writing,
`temperature_c` / `humidity_pct` by reading. The air-quality levels and
maintenance signs follow the app's definitions only; the `*_raw` sensor values
have no known unit.

## Purify side and humidify side

The unit keeps separate course / fan-speed settings for the purify side and the
humidify side. The `humidify` field of `POST /course` and `POST /fan-speed`
picks the side they write; `/status` reports the current side (its
`humidify`). On the MCK706A a change on one side is mirrored to the other a
few seconds later.

`POST /humidity-setting` writes to the course named in `course`, even while
`humidify` is `false`; it applies once humidifying with that course. Because
of the mirroring, right after a purify-side course change
`settings.courses.humidify` still shows the previous course; choose the
`course` to send as SKILL.md describes.

## Raw dsiot layer (`/tree`, `/read`, `/write`)

### Properties under `adr_0100.dgc_status`

`GET /tree` returns every decoded leaf of this container, keyed by these paths.
For enum-like properties `max` is a little-endian hex bitmask of supported
values (bit n = value n; `5F00` is `0x005F`), not an upper bound.

| Field                                                           | Property path                                                                     | Encoding                                                                       |
| --------------------------------------------------------------- | --------------------------------------------------------------------------------- | ------------------------------------------------------------------------------ |
| power                                                           | `e_1002/e_A002/p_01`                                                              | `00` / `01`                                                                    |
| humidify                                                        | `e_1002/e_3001/p_3F`                                                              | `00` purify, `01` dehumidify + purify (not on MCK706A), `02` humidify + purify |
| course                                                          | `e_1002/e_3007/p_01` (purify side) / `p_03` (humidify side)                       | 2 bytes LE; low byte = index into the value list, high byte `00`               |
| fan_speed                                                       | `e_1002/e_3007/p_04` (purify side) / `p_06` (humidify side)                       | 1 byte, index into the value list                                              |
| humidity_setting                                                | `e_1002/e_3007/p_12` .. `p_1C` (humidify side, one property per course, in order) | 1 byte, index into the value list                                              |
| temperature_c                                                   | `e_1002/e_A00B/p_01`                                                              | int16 LE, 0.5 °C units                                                         |
| humidity_pct                                                    | `e_1002/e_A00B/p_02`                                                              | 1 byte, %                                                                      |
| pm25_level / dust_level / odor_level                            | `e_1002/e_3007/p_1D` / `p_1E` / `p_1F`                                            | 1 byte, 0..5                                                                   |
| pm25_raw / dust_raw / odor_raw                                  | `e_1002/e_3007/p_26` / `p_27` / `p_28`                                            | 3 bytes LE                                                                     |
| water_supply_sign / filter_drying / deodorizing_filter_off_sign | `e_1002/e_3007/p_20` / `p_29` / `p_3E`                                            | 1-byte flag                                                                    |
| streamer_maintenance_sign                                       | `e_1002/e_3001/p_40`                                                              | 1-byte flag                                                                    |
| error_code                                                      | `e_1002/e_A004/p_09`                                                              | ASCII                                                                          |

Properties without an official definition (parts of `e_3007/p_2B`..`p_3D`,
`e_205E`, `e_205F_*`) are not in `/status`; inspect them with `GET /tree`
(poll it repeatedly and watch which values change).

### POST /read

Read-only. Each target must start with `/dsiot/` and contain no `..` or
`://`. The response (untyped in the OpenAPI document) is the raw dsiot
responses keyed by address (`fr`). Each has `rsc` (`200x` = OK; errors such as
`4041` come back inside the HTTP 200, so check each) and a property-node tree
`pc` — nodes carry `pn` (name), `pt` (`1` = container with `pch` children,
else leaf), `pv` (leaf value), `md` (encoding meta: `pt` = `b`/`i`/`s`,
`mi`/`mx` = hex bounds or bitmask).

Known addresses (`/dsiot/edge` lists all of them in one read):

| Address                                             | Contents                                                               |
| --------------------------------------------------- | ---------------------------------------------------------------------- |
| `/dsiot/edge/adr_0100.dgc_status`                   | Control + sensors (backs `/status`, `/tree`, all setters)              |
| `/dsiot/edge.adp_i`                                 | Adapter info: firmware / MAC / setup-AP SSID / api_ver (backs `/info`) |
| `/dsiot/edge.adp_d`                                 | User settings: name / LED / timezone (backs `/info`)                   |
| `/dsiot/edge.adp_r`                                 | Wi-Fi connection state: connected SSID / RSSI (backs `/info`)          |
| `/dsiot/edge.dev_i`                                 | Device type (`1D` = air purifier) (backs `/info`)                      |
| `/dsiot/edge.adp_f`                                 | Firmware kind and auto-update flag                                     |
| `/dsiot/edge/adr_0100.scdl_t.info` / `.scdl_t.body` | Weekly schedule timer (JSON values)                                    |
| `/dsiot/edge/adr_0200.dgc_status`                   | Empty on this unit (outdoor-unit slot)                                 |

`adr_0100.history` and `adr_0100.i_power.*` answer `4041` on this unit.

### POST /write

Raw write to one dsiot property; `to` is a container address: same rules as
`/read`, and its last segment must contain a `.` (e.g.
`/dsiot/edge/adr_0100.dgc_status`; `/dsiot/edge` → 422). The response is `{"written": {to, entity_path, pv}, "result": <dsiot
response>}` — `written` echoes the request, `result` is the unit's answer.
Destructive — can change arbitrary unit
settings. Confirm with the user first and prefer the purpose-built endpoints
(`/power`, `/humidify`, `/course`, `/fan-speed`, `/humidity-setting`) when
they cover the need. `confirm` must be the JSON `true` (`1` or `"true"` →
422).

The unit stores values outside its supported set as-is. Before writing, read
the property at the `to` you will write — `GET /tree` for
`/dsiot/edge/adr_0100.dgc_status` (`min` / `max`), `POST /read` for other
containers (`md.mi` / `md.mx`) — and go on only if the property is there (and,
for `/read`, the target's `rsc` is `200x`). Note its current `pv`, and write
only a supported value: within the bounds for a numeric property; for an
enum-like one, a value n whose bit is set in `max` / `md.mx` (a bitmask, not
an upper bound). The bounds and the mask are little-endian hex as the unit
reports them (`5F00` is `0x005F`). A bit set in `max` doesn't mean `/status`
can decode the value, so prefer the setter for a property one writes (below).
Send `pv` as a hex string, numbers little-endian, of the byte length the
property's encoding uses (the table above gives it for its numeric and flag
properties). Don't write a property whose encoding, byte length or supported
values you can't tell from these. Read its `pv` back afterwards (`value` in
`/tree` is the same for `02` and `0200`). To find out what a property does,
read it (`/tree`, `/read`) instead of writing to it.

A value `/status` can't decode (e.g. `01` to the changeover property, a course
index ≥ 11 on the current or the humidify side, or a `pv` of another byte
length) leaves `GET /status` returning 502 until a supported value is
restored; a course / fan speed / humidity setting only `settings` uses shows
as `null` there instead. When the user asks to restore it, do so with the
setter that writes that property where one does (`/power` for the power;
`/humidify` for the changeover; `/course` / `/fan-speed` with `humidify` for
either side; `/humidity-setting` with `course`), otherwise with another
`/write` under the conditions above; if they don't settle a value to write,
report that instead of writing. While `/status` answers 502, `choices` is
unavailable: for an enum-like property, check the value against its `max` in
`GET /tree` (a little-endian bitmask: bit n = value n); the setter still
answers `409` to an unsupported one.
