# ADR-005: idempotent booking with an Idempotency-Key

## Status
Accepted (P11).

## Context
A client that sends `POST /reservations` and gets no answer (timeout, dropped connection, app restarted) cannot know whether the booking was saved. If it retries blindly and the first request did succeed, the retry either books a second room or, for the same room, gets 409 Unavailable for the guest's own booking (seen on the P10 code). If it does not retry, a guest may think she has no room. Both are wrong.

## Decision
- The client sends an optional header `Idempotency-Key` (a random value per booking attempt) and keeps it for its retries.
- Table `idempotency_keys (key PRIMARY KEY, request_hash, reservation_id, created_at)`.
- In one database transaction: insert the key with the request hash (md5 of `guestName|guestEmail|room|checkIn|checkOut`), make the booking, store the `reservation_id` on the key row, commit. A refused booking releases the key (the whole transaction rolls back).
- A retry hits the primary key (SQLSTATE 23505, and only that is caught): same hash → answer 201 with the stored reservation; different hash → 422 `IdempotencyKeyReused`.
- Without the header the endpoint behaves exactly as before.
- Clients retry with `withBackoff`: exponential backoff from 100 ms doubling to 3,200 ms, full jitter, and a deadline measured on a monotonic clock that counts the attempts too.

## Consequences
- A retried booking never creates a second reservation and never answers 409 to its own guest.
- Keys must live longer than any client keeps retrying. If they are deleted too early (for example after 1 minute while a phone retries after 5), the retry is a new request again and can double-book or get 409. Keys are kept for now; a cleanup job after 24 hours is planned.
- Every booking with a key costs one more insert and one more update in the same transaction.

## Rejected
- "Just check whether the booking exists": a guest may really want two bookings with the same details, and between the check and the insert another retry can arrive (the same check-then-act race as P09).
- Retry without a key: unsafe, see Context.
- Keep the keys in app memory: lost on restart, and not shared between two app instances.
