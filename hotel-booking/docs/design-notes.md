# P03 design notes

## Why design before code
Low-level design decides which classes the program has, what data each class keeps, which methods it offers and which class calls which, before the code is typed. Then one rule (like the overlap check) has one home and every screen calls it.

## Where the methods live
- `cancel()` lives in `Reservation`, because cancelling only changes the reservation's own status (Confirmed → Cancelled) and nothing else needs to be touched.
- `hasOverlap()` lives in `ReservationStore`, because only the store can see all reservations of a room; one reservation alone cannot know about the others.

## Activity traces
- Omar, R7, 13–15 Nov (Maya has 12–14): check-out after check-in? Yes. A Confirmed booking shares a night? Yes, the night of the 13th → ends at "Unavailable · save nothing".
- Nora, R7, 14–16 Nov (Maya has 12–14): check-out after check-in? Yes. A Confirmed booking shares a night? No, Maya leaves on the 14th → save as Confirmed, send email → "Accepted R102".
- Omar, R8, 15–15 Nov: check-out after check-in? No, 15 is not after 15 → ends at "InvalidDates · save nothing". The second diamond is never reached.

## Prediction
Nora R7 14–16: Accepted, id R102 (R101 is Maya's, Omar's request saved nothing, so the next id is R102).
Result: "Nora books R7 14-16 Nov: Accepted R102". The prediction was right.

## The race
Prediction: R7 will have 2 Confirmed reservations for 12–14 November, because the half-second pause comes after the check.

Result:
```
Maya and Omar both book R7 for 12-14 Nov at the same moment...
Maya: Accepted R101
Omar: Accepted R102
Confirmed reservations for R7 on 12-14 Nov: 2
Double booking! Both requests checked before either one saved.
```

What happened: both requests ran `hasOverlap` on an empty store and got false, and only then each one saved its own reservation, so R7 has two guests on the same nights. The problem sits between `store.hasOverlap(room, stay)` and `store.save(reservation)` in `reserve`: the answer of the check is already old when the save happens (check, then act).

# P04 design notes

## Refactoring
A refactoring changes how the code is organised (files, names, who depends on whom) but not what the app does for a guest.

Must stay the same:
- the tests: the same tests pass before and after, without changing a test body
- the demo: the same nine lines, in the same order
- the race: `--race` still double-books R7 (we do not fix it in P04)

## What our code breaks
- `BookingService` (D, dependency inversion): its constructor asks for the concrete `ReservationStore` list class and the concrete `EmailSender`. A test cannot give it a fake sender, and moving the reservations to a database later means editing BookingService itself.
- `BookingService` (O, open/closed): to send an SMS instead of an email we would have to open `reserve` and change it, so every new channel risks breaking the booking rule that lives in the same method.

## Target design
`BookingService` depends only on two interfaces: `ReservationStore` (kept by `InMemoryReservationStore`) and `NotificationSender` (kept by `EmailNotificationSender`, `SmsNotificationSender` and, in tests only, `FakeNotificationSender`). Only `bin/main.dart` chooses the real store and the real sender. See the draw.io page "Classes - after".

## Proof
- tests: 6 passed after the refactor, no test body changed (8 after step 7, with R6 and SMS)
- demo: same nine lines as P03
- race: still "Double booking!", 2 confirmed reservations for R7

## Step 7
- Rule R6 written first as a test with `FakeNotificationSender(fail: true)`; it was red until `reserve` caught the failure and returned `Accepted R101` with `notificationFailed = true`.
- `SmsNotificationSender` was added as a new class; `booking.dart` was not edited for it. That is the O in SOLID working.

# P06 design notes

## Before
- tests: 8 passed
- demo: the nine lines from P03
- race: "Double booking!" (2 confirmed reservations for R7)

## Modules

| Module | Folder | Public contract (`<module>.dart`) | Internal code (`src/`) |
|---|---|---|---|
| Rooms | `lib/rooms/` | `Room`, `RoomCatalog` | `InMemoryRoomCatalog` |
| Reservations | `lib/reservations/` | `DateRange`, `Guest`, `Reservation`, `ReservationStatus`, `ReservationStore`, `BookingResult`, `BookingService` | `InMemoryReservationStore` |
| Payments | `lib/payments/` | `PaymentStatus`, `PaymentService` | `SimulatedPaymentService` |
| Notifications | `lib/notifications/` | `Confirmation`, `NotificationSender` | `EmailNotificationSender`, `SmsNotificationSender` |

Only `bin/main.dart` imports `src/` files: it is the wiring that picks the real catalog, store and sender.

Notifications now has its own message, `Confirmation` (reservationId, guestEmail, roomNumber, checkIn, checkOut). It does not import Reservations any more, so the arrow on the context map (Reservations announces, Notifications listens) is now true in the code.

## Architecture rules
1. Reservations may use other modules only through their public contract file, never their `src/` code.
2. Rooms depends on no other module.
3. Payments and Notifications never depend on Reservations.

`test/architecture_test.dart` reads the import lines of every file under `lib/` and checks the three rules. 8 + 3 = 11 green.

## Broken on purpose
I added `import 'package:hotel_booking/notifications/src/email.dart';` and an `EmailNotificationSender` field to `lib/reservations/src/booking.dart`. Rule 1 failed: "Reservations uses only the public contracts of other modules", with the message `lib/reservations/src/booking.dart imports package:hotel_booking/notifications/src/email.dart`. Rules 2 and 3 stayed green. I removed the two lines: 11 green again.

## After
- tests: 11 passed (8 booking tests + 3 architecture checks)
- demo: the same nine lines
- race: still "Double booking!"

The same as Before, so moving the code into modules changed no behaviour.

# P07 design notes

## API decisions
1. Resources, not actions: `GET /rooms/availability`, `POST /reservations`, `DELETE /reservations/{id}`. The verb says what happens, so the URL does not need "book" or "cancel".
2. Errors are problem details (RFC 9457) with a fixed `title` a client can test (`InvalidDates`, `InvalidRequest`, `UnknownRoom`, `Unavailable`, `NotFound`) and the right status code: 400 for a bad request, 409 when the room is taken, 404 for an unknown or already cancelled id.
3. The search is paged with `limit` (1–100, default 20) and `after` (the last room number seen), and answers `next`, so a hotel with many rooms never sends one huge list.

The contract is `docs/openapi.yaml`; the app serves it at `GET /openapi.yaml`.

## API tests
`test/api_test.dart` calls the shelf handler directly with the list store (no PostgreSQL needed):
- `GET /rooms/availability?checkIn=2026-11-12&checkOut=2026-11-14` → 200 with R7 and R8.
- `POST /reservations` Maya R7 12–14 → 201 R101, then Omar R7 13–15 → 409 Unavailable.
- `POST /reservations` with checkOut = checkIn → 400 InvalidDates as `application/problem+json`.
- `DELETE /reservations/R101` → 204, the same again → 404 NotFound.

I changed the expected 409 to 201 once: the test failed with `Expected: <201> Actual: <409>`, so the test really checks the answer. Changed it back.

## After
- checks: 15 green (8 booking + 3 architecture + 4 API); demo and race print the same lines as before
- the seven requests: all ✓ (docs/api-check.md)
- restart check: R102 survived a restart; the database shows R101 Cancelled and R102 Confirmed

# P08 design notes

## Cache rule
Booking never reads the cache: only the free-room search may be answered by Redis, every booking and cancel goes to PostgreSQL and then invalidates.

## After
- checks: 17 green (2 new cache tests)
- measurements: no cache 2,000 queries, p95 1.3 ms; cache 2 queries, 999 hits, p95 0.9 ms
- stale result: R7 still listed after Maya's booking without invalidation (Omar still got 409); with invalidation the third search shows R8 only

# P09 design notes

- `reservation_ids` sequence: ids no longer come from counting rows, so two requests can no longer both get R101.
- Reproduced the double booking with one instance and with two (5080 + 5081); the list store's check-and-append protects `--race` only inside one process.
- Kept: the exclusion constraint in `db/init.sql` (`btree_gist`); `PostgresReservationStore` maps 23P01 to `OverlapRejected` → 409 Unavailable.
- Checks: 19 green (2 new: two bookings at the same moment give one reservation; the store refuses an overlapping save without the pre-check).
- Details and costs: docs/interleaving.md and docs/adr-003-booking-concurrency.md.

# P10 design notes

## Which concurrency shape
- Actor per room: rejected, nothing here needs one owner per room; the booking rule already lives in the database (ADR-003).
- Reactive pipeline: rejected, there is only one stage after the booking (send the email).
- Fork–join: rejected, nobody waits for the email; the request does not need its result.
- Structured concurrency: rejected, the email must outlive the request that caused it.
- Software transactional memory: rejected, there is no shared in-memory state to update together.
- Kept: a bounded queue with one worker, because the email is one fire-and-forget stage that the request causes but does not own, and a bound turns overload into a counted refusal instead of growing memory.
- What it still cannot do: survive a killed process; queued emails are lost and nothing remembers them (an outbox fixes that).

## After
- checks: 22 green (3 new queue tests)
- one booking with a 1 s mail server: about 1 s inside the request, 45 ms with the queue
- burst of 30, capacity 10: 30 × 201, 11 accepted, 19 rejected, queued ≤ 10; Ctrl+C drains all 11

# P11 design notes

- Step 1 test: "the same key twice makes one booking and returns the same id" POSTs Maya's booking twice with `Idempotency-Key: k-7f3a` and expects two identical 201 answers and 1 reservation. On the P10 code the second request got **409 Unavailable for Maya's own room** (the client retried after a lost answer and was told her own room was taken). I saw the same with curl against the P10 app.
- The duplicate-key error (SQLSTATE 23505 on `idempotency_keys`) now means "this request was already made": roll back to the savepoint, read the stored `reservation_id` and `request_hash`, and answer the first booking again (201 R101), or 422 `IdempotencyKeyReused` if the hash differs.
- With the P11 app: same key twice → 201 R101 twice; same key with Omar's R8 request → 422; a new key `k-9b21` → 201 R102. `idempotency_keys` holds k-7f3a → R101 and k-9b21 → R102, the reservations table holds exactly R101 and R102.
- Checks: 26 green.

# P12 design notes

## Why the refresh said 404
Maya's booking R101 was committed on the primary, but her refresh was read from the replica, whose replay I had paused, so the replica honestly did not have R101 yet (`404`, `Hotel-Read-From: replica`). After `pg_wal_replay_resume()` the same read answered 200 from the replica. Nothing was lost; the read went to a copy that was behind.

## Read your writes
- A 201 from a booking or a 204 from a cancel sets the cookie `hotel-wrote-at` (`Max-Age=5`). For 5 seconds (`HOTEL_READ_YOUR_WRITES_SECONDS`) that browser's reads go to the primary; everybody else reads the replica.
- Replay paused, Maya books R8 with the cookie: with the cookie R102 → 200 `Hotel-Read-From: primary`; without it → 404 from the replica; with the cookie 6 s later → 404 from the replica (window over). After resuming, R102 → 200 from the replica.

## After
- checks: 30 green
- docs/openapi.yaml 1.4.0: `GET /reservations/{id}`, header `Hotel-Read-From`, `Set-Cookie` on 201 and 204
- replica stopped: reads fall back to the primary, bookings carry on; primary back to `async`

# P12b design notes

- New: payments database (`db/payments.sql`, accounts and payments), `decisions` table in the hotel database, `lib/api_commit.dart` (TwoPhaseCommit, PostgresParticipant, PostgresDecisionLog), in-memory and PostgreSQL payment services, deposit of 120 EUR a night in `BookingService`, 402 DepositDeclined and 503 NotBooked, openapi 1.5.0. The simulated payment service is gone.
- Checks: 34 green (2 deposit tests, 2 coordinator tests that record the protocol in order).
- With the app: Nora R8 → 201 R101; Ali R7 → 402 (he has 100, two nights cost 240); payments stopped → Maya R8 503 in 0.03 s; payments started → 201 R104. Three decisions, three payments, nothing prepared on either side.
- Killed between the phases: see docs/two-databases.md. The decision row is what made finishing by hand safe.

# P12c design notes

If the hotel could keep its own money, I would move the deposit inside the hotel database: the booking and its deposit would then be one local transaction, and the saga (with its Pending state, refunds and stuck runs) would not be needed for that step.

- Checks: 48 green (outbox, saga and version-vector tests).
- Details: docs/outbox-trace.md, docs/saga-trace.md, docs/clash-report.md, docs/adr-008-sagas-and-one-database.md.
