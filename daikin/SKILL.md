---
name: daikin
description: "Daikin MCK706A-W humidifying air purifier management. Use when: user asks about room air quality (temperature, humidity, PM2.5 / dust / odor levels), now or over the last hours or days, the purifier's power / humidify / course / fan speed / humidity setting, maintenance signs (water supply, filters), or wants to turn the purifier on/off or change its course. Controls the unit via the daikin-mck706a-api REST wrapper."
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
reverse proxy only admits allowlisted LAN client IPs, and rejects a request
that has an `Origin` header other than `https://daikin.msageha.net` (`null`
included) — a `403` with an nginx HTML page means one of these, not an API
error.

## Key facts

- The table below maps common tasks to endpoints; the live OpenAPI document
  is the source for what each operation takes and returns. Before calling an
  operation, look up its parameters, body and response there (api-reference
  shows how) unless you already did in this task, and follow the document
  where an example here differs from it. Find a task the table doesn't list
  there too.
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
- Always send the write target: `humidify` (the side) to `/course` and
  `/fan-speed`, `course` to `/humidity-setting`. Without it, or with `null`,
  the server picks the target when the write arrives, which can differ from
  the one checked; if the target is unknown (e.g. `null` in `/status`), don't
  write.
  - Side: the side the user named, else the current one (`/status.humidify`).
  - Course for the humidity, the first that applies: the course the user
    specified (by name, or e.g. "the course before the change", read before
    changing it); the course just set for the same request (the humidify side
    follows a purify-side change only a few seconds later, so `settings` may
    still show the previous one); the humidify-side course
    (`/status.settings.courses.humidify`).
- Take the value from `choices` in `GET /status` for that target:
  `courses.<side>`, `fan_speeds.<side>` (`purify` / `humidify`) or
  `humidity_settings.<course>`. An enum value not listed returns `409` and
  nothing is written. A course missing from `humidity_settings` has no humidity
  setting (on the MCK706A `smart` and `moist`, where the unit decides the
  humidity). A `null` list means the unit didn't report the supported
  values or the server can't read them: don't write that target (the server answers `502`). While
  `/status` answers `502` because a property can't be decoded (`detail`
  names it; commands.md shows how to read it), `choices` can't be read:
  report it, and restore the property
  only when the user asks, as api-reference describes (Raw dsiot layer,
  `POST /write`).
- `POST /write` is a raw dsiot property write (`confirm: true` required,
  otherwise 422) and can change arbitrary unit settings — confirm with the
  user and prefer the purpose-built endpoints. The unit stores an
  unsupported value as-is, and one `/status` can't decode makes it answer
  `502` until the property is restored, so before any `/write` follow the
  POST /write section of api-reference (read the property first, write only
  a supported value of the right byte length, read its `pv` back). Don't
  write to the unit to find out what a property does: explore with
  `GET /tree` and `POST /read`, and write only a change the user asked for.
- For a change over time use `GET /history` (temperature, humidity and the
  three levels, up to 30 days, read from Prometheus), not repeated reads of
  `/status`. Its values are averages over 5 minutes or more, so a level can be
  fractional.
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
- Report a write as done only after reading the new state back: in
  `GET /status`, `power` / `humidify`, and for a course, fan speed or humidity
  setting the written target in `settings` (keyed like `choices`; the
  top-level `course` / `fan_speed` / `humidity_setting` cover only the current
  side and the humidify-side course). After `POST /write`, or while `/status`
  answers `502`, read the property in `GET /tree` or `POST /read`.
- Errors: `409` value the unit doesn't accept (for course / fan speed /
  humidity setting: not in the target's `choices`),
  `422` request validation (including a missing `confirm`), `502` unit
  returned an error or an undecodable value (`detail` + dsiot `rsc`, `null`
  unless the unit sent one; `200x` is success; a write may already have
  taken effect — re-read state before retrying), `504` unit unreachable on
  the LAN. On `/history`, `404` / `502` / `504` are about Prometheus, not the
  unit.

## Core operations

| Task                                                                | Endpoint                             |
| ------------------------------------------------------------------- | ------------------------------------ |
| Air & unit state (power/humidify/course/fan/humidity/sensors/signs) | `GET /status`                        |
| Temperature / humidity / air quality over time                      | `GET /history?range={6h,24h,7d,30d}` |
| Turn purifier on/off                                                | `POST /power`                        |
| Humidify + purify / purify only                                     | `POST /humidify`                     |
| Change course                                                       | `POST /course`                       |
| Set manual fan speed                                                | `POST /fan-speed`                    |
| Set humidity target                                                 | `POST /humidity-setting`             |
| Device info (name/device_type/mac/firmware/Wi-Fi SSID & RSSI/led)   | `GET /info`                          |
| Full decoded property tree (sensor exploration)                     | `GET /tree`                          |
| Raw dsiot read (escape hatch)                                       | `POST /read`                         |
| Raw dsiot write (escape hatch, destructive)                         | `POST /write`                        |
| Server health                                                       | `GET /health`                        |

Errors, behavior the OpenAPI document doesn't describe, and how to look up an
endpoint's request/response schema in it: see
[references/api-reference.md](references/api-reference.md). Ready-to-run curl
examples: [references/commands.md](references/commands.md).
