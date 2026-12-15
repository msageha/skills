---
name: epgstation
description: "EPGStation TV recording service. Use when: user asks about TV programs, schedules, recordings, or reservations. Controls EPGStation via REST API for browsing what's on TV, searching programs, managing recordings and auto-recording rules."
homepage: https://epgstation.msageha.net
metadata:
  openclaw:
    emoji: "📺"
    requires:
      bins:
        - curl
        - jq
---

# EPGStation

Base URL: `https://epgstation.msageha.net/api` (EPGStation v2.10.0).

## Key facts

- The table below maps common tasks to endpoints; the server's OpenAPI
  document is the source for what each operation takes and returns. Before
  calling an operation, look up its parameters, body and response there
  (api-reference shows how) unless you already did in this task, and follow
  the document, with the corrections in api-reference, where an example here
  differs from it. Find a task the table doesn't list there too.
- All timestamps are Unix time in milliseconds, not seconds.
- Pass `isHalfWidth=true` (a query parameter, or a field in the
  `POST /schedules/search` body) on endpoints that take it, for readable
  Japanese text. `GET /channels` `name` is always full-width; use `halfWidthName` there.
- Default `limit` is 24; paginate with `limit`/`offset`.
- `allowEndLack: true` (used in the examples) lets a reservation lose its
  last minutes when it overlaps another recording; set it as the user wants.
- Genre IDs follow ARIB STD-B10 (see references/api-reference.md for the table).
- A `GET` and `POST /schedules/search` only read (a `/streams/...` `GET`
  starts a stream; open one only when the user wants to watch). Any other
  request the user asked for, with
  its target settled, runs without asking again (a reservation, deleting a
  reservation or recording, protect / unprotect included), except the ones
  the bullets below confirm even when asked. Confirm once when you chose it
  yourself or when the request doesn't settle the target.
- Adding, editing, enabling, disabling or deleting a rule (`POST /rules`,
  `POST /rules/keyword`, `PUT` / `DELETE /rules/{ruleId}` …) can create and
  remove many reservations, which the request doesn't show: confirm it even
  when the user asked for it, saying which programs it affects.
- Right before deleting a recording or one of its files, read the recording
  (`GET /recorded/{recordedId}`: `isRecording`, `isProtected`,
  `videoFiles`; for a file, the recording whose `videoFiles` lists it), and
  send neither deletion unless it reads
  `isProtected: false`: a protected recording can't be deleted until it is
  unprotected, and `DELETE /recorded/{recordedId}` cancels the recording's
  encodes before it fails. Deleting a recording is irreversible, so name the
  recording when you confirm. Deleting one that is still recording stops the
  recording first. `DELETE /videos/{videoFileId}` deletes one file of a
  recording, but the whole recording when it is still recording (stopping
  it) or when the file is its last one: confirm then even when the user
  asked for it, naming the recording.
- `POST /encode` requires `removeOriginal`: send `false` unless the user
  asked to delete the source file.
- Confirm these even when the user asked for them, saying what they remove
  or stop:
  - `POST /recorded/cleanup` irreversibly deletes every file in the
    recording directories that EPGStation has no record of (files placed
    there by hand included), and the records of video files missing on disk
    (except in protected recordings), which deletes the whole recording when
    it is still recording or the file was its last one.
  - `POST /thumbnails/cleanup` deletes thumbnail files EPGStation has no
    record of, and the records of missing thumbnail files.
  - `DELETE /streams` stops every stream, other viewers' included.

  The cleanups answer `200` without saying which files they removed
  (failures only reach the server log), and no `GET` lists them: report the
  files' removal as unconfirmed.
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
- To reserve a program, search for it first to get its `programId`; when
  more than one program fits the request, show the candidates and let the
  user choose. A time-range reservation needs no search.
- Report a write as done only after reading it back: `GET /reserves/{reserveId}`
  or `GET /reserves` for a reservation, `GET /rules/{ruleId}` for a rule, and
  `isProtected` in `GET /recorded/{recordedId}` after protect / unprotect,
  and the matching `GET` for other writes; where no `GET` shows the effect
  (e.g. sending a link to Kodi), report the request as accepted only.
  Deleting a manual reservation makes `GET /reserves/{reserveId}` return
  `404`; deleting one a rule made (other than an event relay) keeps it with
  `isSkip: true` (or `isOverlap: true`). After either deletion of a
  recording or a file, read `GET /recorded/{recordedId}`: a `404` shows the
  whole recording's record is gone (a file deletion can cause it, as above),
  and a `200` without the file's ID in `videoFiles` shows that file's record
  is gone. The server deletes the record even when removing the file from
  disk fails, so report the file's removal as unconfirmed.

## Core operations

| Task                                 | Endpoint                                                            |
| ------------------------------------ | ------------------------------------------------------------------- |
| Currently broadcasting               | `GET /schedules/broadcasting`                                       |
| Channel list                         | `GET /channels`                                                     |
| Channel schedule                     | `GET /schedules/{channelId}?startAt=<ms>&days=<n>&isHalfWidth=true` |
| Program detail                       | `GET /schedules/detail/{programId}`                                 |
| Search programs                      | `POST /schedules/search`                                            |
| Reserve (by program or time range)   | `POST /reserves`                                                    |
| List reservations                    | `GET /reserves`                                                     |
| Reservation detail / edit / delete   | `GET`, `PUT` (manual reservations), `DELETE /reserves/{reserveId}`  |
| Un-skip / un-overlap a reservation   | `DELETE /reserves/{reserveId}/skip`, `/overlap`                     |
| Reservation counts (conflicts/skips) | `GET /reserves/cnts`                                                |
| Currently recording                  | `GET /recording`                                                    |
| List / search recorded, detail       | `GET /recorded`, `GET /recorded/{recordedId}`                       |
| Protect / unprotect recorded         | `PUT /recorded/{recordedId}/protect`, `/unprotect`                  |
| Delete recorded                      | `DELETE /recorded/{recordedId}`                                     |
| Auto-recording rules                 | `POST`, `GET /rules`; `GET`, `PUT`, `DELETE /rules/{ruleId}`        |
| Enable / disable a rule              | `PUT /rules/{ruleId}/enable`, `/disable`                            |
| Encoding queue                       | `GET`, `POST /encode`, `DELETE /encode/{encodeId}`                  |
| Disk space of the recording storage  | `GET /storages`                                                     |

How to look up an endpoint's parameters and request/response schema in the
OpenAPI document, behavior it doesn't show, and the genre table: see
[references/api-reference.md](references/api-reference.md). Ready-to-run curl
examples: [references/commands.md](references/commands.md).
