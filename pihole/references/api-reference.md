# Pi-hole API Reference

Base URL: `https://pihole.msageha.net/api`
Pi-hole REST API v6. This file was checked against FTL v6.9 and v6.9.1 (docker
images `pihole/pihole:2026.11.0` and `2026.12.0`); `GET /info/version` returns
the running version. Requests to this instance don't need any
authentication header/cookie; the reverse proxy admits only allowlisted LAN
client IPs (`403` with an nginx HTML page otherwise). Requests Pi-hole judges
cross-site (from `Sec-Fetch-Site` or `Origin`) get `401` `unauthorized` from
Pi-hole itself. Interactive docs: `https://pihole.msageha.net/api/docs/`.

This file holds what the OpenAPI document doesn't say. Read endpoint lists,
parameters and request/response schemas from the OpenAPI document.

## Endpoints and schemas

The instance serves its own OpenAPI document as YAML files that refer to each
other (`https://pihole.msageha.net/api/docs/specs/main.yaml`, which refers to
`stats.yaml`, `domains.yaml`, …). `scripts/openapi-bundle.sh` fetches them and
prints one JSON document with local `$ref`s (it needs mikefarah's `yq` 4.47.1
or later), which `scripts/openapi-operation.jq` reads like any other skill's
document. Paths in the document omit the `/api` prefix. Bundle once per task
and look up operations in the saved file (`<skill-dir>`: the directory of this
skill's SKILL.md):

```bash
set -o pipefail
# Prints the saved file's path (<doc-file> below); on a failure it removes the file
doc=$(mktemp) && { "<skill-dir>/scripts/openapi-bundle.sh" > "$doc" && echo "$doc" || { rm -f "$doc"; false; }; }

# List operations
jq -er '.paths | to_entries[] | .key as $p | .value | to_entries[] | select(.value | type == "object")
  | "\(.key | ascii_upcase) \($p)  \(.value.summary // "")"' "<doc-file>"

# One operation with its $refs inlined
jq -e -f "<skill-dir>/scripts/openapi-operation.jq" --arg method post --arg path '/domains/{type}/{kind}' "<doc-file>"
```

Delete the saved file at the end of the task. The document leaves many
statuses, enum values and behaviors undocumented; the rest of this file covers
those that matter here.

## Authentication

All endpoints on this instance return data without needing a session.

If a password is ever configured, `POST /auth` returns a session id that the
API takes as the `sid` header, cookie or query parameter (valid 5 minutes by
default, extended by each authenticated request); the password and session id
are secrets, so the user logs in, not the agent. `GET /auth/app` generates a
long-lived application password and `GET /auth/totp` a new 2FA secret: don't
call them; the user sets them up.

## Behavior the OpenAPI document doesn't show

Blocking (`/dns/blocking`)

- `POST` requires `blocking` (omitted → `400`). Only a positive `timer` sets a
  timer: `0`, a negative value, `null` or no `timer` means none, and clears a
  running one. The request applies to every client.
- A restart (`POST /action/restartdns` included) while a timer runs: up to FTL
  v6.9 the timer is lost and the state it was to end stays (blocking disabled
  for a while stays off for good); from v6.9.1 the temporary state ends at the
  restart and the one the timer would have switched to applies (blocking comes
  back on early).

Query log (`GET /queries`)

- `from` / `until` are Unix time in seconds (`from` inclusive, `until`
  exclusive).
- `length` defaults to 100 and is capped at 10000 per response. To page, send
  the same `length` each time and advance `start` by it, keeping the same
  filters. New queries keep arriving, so bound the set with `until` and send
  back the first response's `cursor` (an upper bound of query IDs; it doesn't
  advance). Rows can still age out of the in-memory log meanwhile.
- `list_id` is the entry that decided the query. A negative value is an
  adlist (gravity / antigravity match) encoded as `-(id + 2)` — `-6` is adlist
  `4` in `GET /lists`; a non-negative value is a domain-rule ID from
  `GET /domains`; `null` if none. `ede.code: -1` means no Extended DNS Error.

Statistics

- `count` defaults to 10 on `/stats/top_domains` and `/stats/top_clients`, and
  to 1 on `/stats/recent_blocked`.
- `GET /stats/top_clients` with `blocked=false` (the default) ranks clients
  by all their queries, unlike `/stats/top_domains`, which then ranks
  permitted queries only.

Domains and adlists

- `POST /domains/{type}/{kind}` requires `domain` and `POST /lists` requires
  `address` (a non-empty string or array; `400` otherwise), though the
  document marks neither as required.
- `PUT /domains/{type}/{kind}/{domain}` moves an entry when the body's
  `type` / `kind` differ from the path's: the path names the list the entry
  goes to, the body the list it is in now (send both `type` and `kind`).
  Without them it replaces the entry in the path's list. If the entry isn't
  in the body's list, it creates the entry in the path's list, or replaces
  the one already there, instead of failing; if it is in both lists, the move
  fails. Read both lists before a move.
- `POST /domains/{type}/{kind}` with several domains returns `201` even when
  some fail; failed items are listed in `processed.errors`.
- `GET /lists` `status`: `1` updated, `2` unchanged, `3` download failed
  (previous copy used), `4` download failed (no copy, list empty).
- `/lists` takes the `type` query parameter (`allow` / `block`) on `POST`,
  `PUT` and `DELETE` too; on `GET` omit it for both kinds. `{list}` is the
  URL-encoded address.
- `PUT /lists/{list}` and `PUT /domains/{type}/{kind}/{domain}` (a move
  included) replace the entry: an omitted `enabled` becomes `true`
  (re-enabling a disabled entry) and an omitted `comment` becomes `null`, so
  send the current `enabled` and `comment` when you don't change them, and
  read the entry back afterwards. Send `groups` only to change them: omitted,
  the entry keeps its groups; sent, they replace the current ones.
- `PUT /lists/{list}` can't move an adlist between `block` and `allow`: the
  `type` query parameter selects the entry, and naming the other type creates
  or updates a second entry with the same address, leaving the first. To move
  one, add it with the new type and delete the old entry.

Devices

- `GET /network/devices` returns 10 devices with up to 3 addresses each
  unless `max_devices` / `max_addresses` ask for more.
- `GET /network/devices` has no per-device `name`: names are per IP under
  `ips[].name`, usually `null` unless reverse DNS resolves it.

Actions

- `POST /action/gravity` streams `text/plain` and answers `200` once
  streaming starts: a failure shows as `Gravity failed` at the end of the body.
  Afterwards check each list's `status`; `gravity.last_update` in
  `/stats/summary` is the update time, not proof that DNS uses the new data
  (check the query log for that).
- `POST /action/restartdns` stops resolution briefly and ends a pending
  blocking timer (see Blocking).
- `POST /action/flush/logs` deletes the in-memory log and the last 24 h from
  the database; `POST /action/flush/network` deletes the network table. Both
  are irreversible.
