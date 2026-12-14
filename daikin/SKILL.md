---
name: daikin
description: "Daikin MCK706A-W humidifying air purifier management. Use when: user asks about room air quality (temperature, humidity, PM2.5 / dust / odor levels), the purifier's power / humidify / course / fan speed / humidity setting, maintenance signs (water supply, filters), or wants to turn the purifier on/off or change its course. Controls the unit via the daikin-mck706a-api REST wrapper."
metadata:
  openclaw:
    emoji: "🌀"
    requires:
      bins:
        - curl
        - jq
---

# Daikin MCK706A

Base URL: `https://daikin.msageha.net/api` (FastAPI wrapper around the Daikin
MCK706A-W local `dsiot` API). Requests to this instance don't need any
authentication header/cookie; the server talks to the unit directly. The
reverse proxy only admits allowlisted LAN client IPs, and rejects requests
whose `Origin` header names another site — a `403` with an nginx HTML page
means one of these, not an API error.

## Key facts

- Requests are serialized behind a server-side lock; call endpoints
  sequentially, don't fan out parallel requests.
- `course` / `fan_speed` / `humidity_setting` are named values taken from the
  official DAIKIN Smart App definitions and verified by writing to the real
  unit — report them by name. `pm25_level` / `dust_level` / `odor_level` are
  `0` (clean) .. `5`; the `*_raw` sensor values have no known unit — present
  them as relative readings.
- Purpose-built controls, run without further confirmation when the user asks
  for the change: `POST /power`
  (`{"on": bool}`), `POST /humidify` (`{"on": bool}` — `true` humidify +
  purify, `false` purify only), `POST /course`
  (`{"course": "<name>", "humidify": <bool>}`), `POST /fan-speed`
  (`{"fan_speed": "<name>", "humidify": <bool>}`, only takes effect while
  `course` is `manual`) and `POST /humidity-setting`
  (`{"humidity_setting": "<name>", "course": "<course>"}`).
- Always send the write target (`humidify` / `course`); without it the server
  picks the target when the write arrives, which can differ from the one
  checked; sending `null` is the same as omitting it, so if the value to send
  is `null` in `/status`, don't write. `humidify` is the side, the current one
  being `/status.humidify`. `course` is the course the humidity applies to:
  the course the user named, else the course you just set in this task, else
  the humidify-side course — `/status.course` while
  humidifying; while purifying only, the humidify side lags a course change by
  a few seconds and `/status.course` is the purify side, so read it from
  `GET /tree` (commands.md).
- Take the value from `choices` in `GET /status` for that target:
  `courses.<side>`, `fan_speeds.<side>` (`purify` / `humidify`) or
  `humidity_settings.<course>`. A value not listed returns `409` and nothing
  is written. A course missing from `humidity_settings` has no humidity
  setting (on the MCK706A `smart` and `moist`, where the unit decides the
  humidity). A `null` list means the unit didn't report the supported
  values: don't write that target (the server answers `502`).
- `POST /write` is a raw dsiot property write (`confirm: true` required,
  otherwise 422) and can change arbitrary unit settings — confirm with the
  user and prefer the purpose-built endpoints.
- The unit stores out-of-range values as-is; one `/status` can't decode makes
  it return 502 until the property is restored. So before `POST /write`, read
  the property (`GET /tree` for `dgc_status`, `POST /read` for other
  containers) and note its `pv`.
- Write only a supported value. For a numeric property that is `min`..`max`
  in `/tree` (`md.mi`..`md.mx` in `/read`). For an enum-like property `max`
  (`md.mx`) isn't an upper bound but a bitmask of the supported values (bit n
  = value n): write a value n whose bit is set, not the mask itself.
- After `POST /write`, read the property back. Don't write to the unit to
  find out what a property does: explore with `GET /tree` and `POST /read`,
  and write only a change the user asked for.
- `POST /read` and `GET /tree` are read-only and safe; `POST /read` returns
  per-address dsiot errors inside a 200, so check each `rsc`.
- Send requests as commands.md does, with `curl -sSf` under
  `set -o pipefail`. A failed connection or an HTTP status of 400 or above
  then exits non-zero and prints the error to stderr instead of the body, so
  an error body never reaches a jq filter, which would print it or turn its
  missing fields into `null` that reads like a result. Treat a write
  as done only when curl exited 0. A 4xx means the request was rejected and
  nothing changed: check it against the operation's schema
  (api-reference) rather than resending it to read the error. After
  a 5xx, a timeout or a dropped connection the write may have taken effect:
  read the state before resending.
- Report a write as done only after reading the new state back. `GET /status`
  shows the current side's `course` / `fan_speed` and the humidify-side
  course's `humidity_setting`. That `humidity_setting` confirms a humidity
  write only while humidifying with the written course (the humidify side may
  still hold the previous course otherwise). Read any other target by name
  with the `GET /tree` command in commands.md, and the property after
  `POST /write` in `GET /tree` or `POST /read`.
- Errors: `409` value the unit doesn't accept (for course / fan speed /
  humidity setting: not in the target's `choices`),
  `422` request validation (including a missing `confirm`), `502` unit
  returned an error or an undecodable value (`detail` + dsiot `rsc`; `200x`
  is success; a write may already have taken effect — re-read state before
  retrying), `504` unit unreachable on the LAN.

## Core operations

| Task                                                                | Endpoint                 |
| ------------------------------------------------------------------- | ------------------------ |
| Air & unit state (power/humidify/course/fan/humidity/sensors/signs) | `GET /status`            |
| Turn purifier on/off                                                | `POST /power`            |
| Humidify + purify / purify only                                     | `POST /humidify`         |
| Change course (smart / manual / pollen / …)                         | `POST /course`           |
| Set manual fan speed (quiet … turbo)                                | `POST /fan-speed`        |
| Set humidity target (low / standard / high …)                       | `POST /humidity-setting` |
| Device info (name/device_type/mac/firmware/Wi-Fi SSID & RSSI/led)   | `GET /info`              |
| Full decoded property tree (sensor exploration)                     | `GET /tree`              |
| Raw dsiot read (escape hatch)                                       | `POST /read`             |
| Raw dsiot write (escape hatch, destructive)                         | `POST /write`            |
| Server health                                                       | `GET /health`            |

Errors, behavior the OpenAPI document doesn't describe, and how to look up an
endpoint's request/response schema in it: see
[references/api-reference.md](references/api-reference.md). Ready-to-run curl
examples: [references/commands.md](references/commands.md).
