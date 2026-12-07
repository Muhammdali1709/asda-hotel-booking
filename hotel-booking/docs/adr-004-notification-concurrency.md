# ADR-004: send confirmations from a bounded in-memory queue

## Status
Accepted (P10).

## Context
With a mail server that needs 1 s per email, each booking answered after about 1 s and 30 bookings took 30.5 s. The guest does not need the email to finish before seeing "Confirmed" (R6 already says a failed email keeps the booking).

## Decision
`QueuedNotificationSender` (Notifications, internal) in front of the email sender: capacity from `HOTEL_QUEUE_CAPACITY` (default 10), workers from `HOTEL_WORKERS` (default 1). A full queue refuses at once and counts it; it never waits. Four counters (accepted, rejected, completed, queued) are published through the Notifications contract and shown on `GET /stats`. On Ctrl+C the app drains the queue before exiting.

## Alternatives
- Send inside the request: simplest, but the guest waits for the mail server (1 s each).
- Unbounded queue: fast for the guest, but memory grows without limit under a burst (29 waiting after 30 bookings).
- Actor per room: one owner per room is not needed; the booking rule is in the database.
- Reactive pipeline: only one stage.
- Fork–join: nobody waits for the result.
- Structured concurrency: the email must outlive the request.
- Software transactional memory: no shared state to protect.

## Consequences
- A booking answers in about 45 ms even when the mail server is slow.
- Under a burst some guests get no email at all: 19 of 30 were refused and only counted.
- A killed process loses every queued email, and nothing records that they were owed.

## When to revisit
- If `notificationsRejected` is above zero in normal running: more workers or a faster provider.
- If an email may never be lost (it must survive a crash): a transactional outbox.
